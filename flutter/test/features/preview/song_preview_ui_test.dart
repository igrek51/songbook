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

      await tester.tap(find.widgetWithText(ChoiceChip, 'Inline'));
      await tester.pumpAndSettle();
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
    'Song Preview wraps title/artist with toolbar below, disables horizontal scroll for lyrics, uses grid icon, and opens side drawer by left-edge drag',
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

      // Toolbar sits strictly below title and artist; chord diagrams uses grid_on icon.
      final transposeBtn = find.byTooltip('Transpose');
      expect(transposeBtn, findsOneWidget);
      expect(find.byIcon(Icons.grid_on), findsOneWidget);
      expect(
        tester.getTopLeft(transposeBtn).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(artistFinder).dy),
      );

      // Pure lyrics + chords must not scroll horizontally.
      final canvasWidget = tester.widget<LyricsCanvasWidget>(
        find.byType(LyricsCanvasWidget),
      );
      expect(canvasWidget.controller.maxScrollX, 0.0);

      // Drag slowly from left edge to open the side menu while staying on preview.
      await tester.dragFrom(const Offset(4, 420), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Drawer), matching: find.text('Songs')),
        findsOneWidget,
      );
    },
  );
}
