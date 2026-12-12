import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/app/theme.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/preview/chord_diagram_painters.dart';
import 'package:songbook/platform/secure_kv.dart';

import 'golden_helper.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

void main() {
  setUpAll(loadAppFontsForGoldens);

  testWidgets('golden: song preview mobile dark with chords, tabs, and strumming', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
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
                  '[Am]Heaven from [G]hell, blue skies from [D]pain\n'
                  '\n'
                  '{section:tab}\n'
                  'e|-------3-------3---|\n'
                  'B|-------3-------3---|\n'
                  'G|---0-------0-------|\n'
                  'D|---2-------0-------|\n'
                  '{/section}',
              metadata: const {
                'chords_notation': 3,
                'strumming_pattern': 'D - DU - UDU',
                'tempo_bpm': 110,
                'metre': '4/4',
              },
            ),
          ],
        ),
      ],
      artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
      syncState: const CatalogSyncState(catalogVersion: 92, lastRevision: 1144),
    );

    final router = createAppRouter(initialLocation: '/song/public/uuid-wish');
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

    await expectLater(
      find.byType(SongbookApp),
      matchesGoldenFile('goldens/song_preview_mobile_dark.png'),
    );
  });

  testWidgets('golden: vector chord diagrams (guitar vertical/horizontal, ukulele, piano)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(540, 560);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fBarre = FretboardVoicing.tryParse('1,3,3,2,1,1')!;
    final cOpen = FretboardVoicing.tryParse('x,3,2,0,1,0')!;
    final ukeG = FretboardVoicing.tryParse('0,2,3,2')!;
    final pianoCmaj7 = PianoChordCalculator.calculate('Cmaj7')!;

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildSongbookTheme(Brightness.dark),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Column(
                      children: [
                        const Text('Guitar F (Vertical)'),
                        const SizedBox(height: 8),
                        FretboardDiagramWidget(
                          voicing: fBarre,
                          spec: InstrumentSpec.guitar,
                          style: ChordDiagramStyle.vertical,
                        ),
                      ],
                    ),
                    Column(
                      children: [
                        const Text('Ukulele G (Vertical)'),
                        const SizedBox(height: 8),
                        FretboardDiagramWidget(
                          voicing: ukeG,
                          spec: InstrumentSpec.ukulele,
                          style: ChordDiagramStyle.vertical,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Column(
                      children: [
                        const Text('Guitar C (Horizontal)'),
                        const SizedBox(height: 8),
                        FretboardDiagramWidget(
                          voicing: cOpen,
                          spec: InstrumentSpec.guitar,
                          style: ChordDiagramStyle.horizontal,
                          width: 220,
                          height: 150,
                        ),
                      ],
                    ),
                    Column(
                      children: [
                        const Text('Piano Cmaj7'),
                        const SizedBox(height: 12),
                        PianoDiagramWidget(voicing: pianoCmaj7, height: 118),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/chord_diagrams_vector.png'),
    );
  });
}
