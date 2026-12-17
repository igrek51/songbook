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
import 'package:songbook/features/preview/lyrics_canvas.dart';
import 'package:songbook/features/preview/preview_panels.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

Future<SongbookDatabase> _pumpPreviewApp(
  WidgetTester tester, {
  required String initialLocation,
  Size size = const Size(420, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final db = SongbookDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalogStore = DriftCatalogStore(db);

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
            key: 'G',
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
            },
          ),
          SongVersion(
            id: 'ver-2',
            songId: 'uuid-wish',
            versionNumber: 2,
            isDefault: false,
            language: 'en',
            key: 'A',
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

      await tester.tap(find.text('+1'));
      await tester.pumpAndSettle();
      expect(find.text('+1'), findsWidgets);

      // Persisted tweak in Drift
      final userStore = DriftUserDataStore(db);
      final tweak = await userStore.getTweak(
        const SongRef(songId: 'uuid-wish', isCustom: false),
      );
      expect(tweak?.transposition, 1);

      // Open docked Autoscroll panel
      await tester.tap(find.byTooltip('Autoscroll'));
      await tester.pumpAndSettle();
      expect(find.text('Autoscroll'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);

      // Open Chord Diagrams modal sheet from song
      await tester.tap(find.byTooltip('Chord diagrams'));
      await tester.pumpAndSettle();
      expect(find.text('Chord Diagrams'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Guitar'), findsOneWidget);
      Navigator.of(tester.element(find.text('Chord Diagrams'))).pop();
      await tester.pumpAndSettle();

      // Open Quick Settings modal sheet and change display style to Inline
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

      await tester.tap(find.widgetWithText(ChoiceChip, 'Inline'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChordsDisplayStylePreview>(
              find.byType(ChordsDisplayStylePreview),
            )
            .displayStyle,
        ChordsDisplayStyle.chordsInline,
      );
      expect(
        (await userStore.getSettings()).chordsDisplayStyle,
        ChordsDisplayStyle.chordsInline,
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

    // Switch to Detector tab -> default C major shape is detected immediately.
    await tester.tap(find.text('Detector'));
    await tester.pumpAndSettle();
    expect(find.text('Detected chords'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'C'), findsOneWidget);

    // Clear all strings and verify empty prompt appears.
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(
      find.text('Mark at least 2 strings on the fretboard.'),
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
      expect(find.byIcon(Icons.exposure), findsOneWidget);
      expect(find.byIcon(Icons.tune), findsOneWidget);
      expect(find.byIcon(Icons.grid_on), findsOneWidget);
      expect(find.byIcon(Icons.speed_outlined), findsOneWidget);
      expect(
        tester.getTopLeft(transposeBtn).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(artistFinder).dy),
      );

      // Collapse & re-expand the toolbar via top-right chevron button.
      await tester.tap(find.byTooltip('Collapse toolbar'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Transpose'), findsNothing);
      expect(find.byTooltip('Expand toolbar'), findsOneWidget);

      await tester.tap(find.byTooltip('Expand toolbar'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Transpose'), findsOneWidget);

      // Transpose -5 stays signed (-5, not +7), then -5 -> -10, then -5 -> -3 (v1 compatible).
      await tester.tap(find.byTooltip('Transpose'));
      await tester.pumpAndSettle();
      final minus5Btn = find.widgetWithText(OutlinedButton, '-5');
      await tester.tap(minus5Btn);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, '-5'), findsOneWidget);
      expect(find.text('+7'), findsNothing);

      await tester.tap(minus5Btn);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, '-10'), findsOneWidget);

      await tester.tap(minus5Btn);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, '-3'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, '-3'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, '0'), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, '+5'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, '+5'), findsOneWidget);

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
        find.descendant(of: find.byType(Drawer), matching: find.text('Songs')),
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
}
