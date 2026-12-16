import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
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
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _CapturingFileBridge extends NoopPlatformBridge {
  String? savedBinaryName;
  Uint8List? savedBinaryBytes;
  String? savedBinaryMimeType;
  PickedBinaryFile? nextPickedBinaryFile;

  @override
  bool get supportsNativeFilePicker => true;

  @override
  Future<bool> saveBinaryFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/zip',
  }) async {
    savedBinaryName = suggestedName;
    savedBinaryBytes = bytes;
    savedBinaryMimeType = mimeType;
    return true;
  }

  @override
  Future<PickedBinaryFile?> pickOpenBinaryFile({
    String accept = '.zip,application/zip',
  }) async => nextPickedBinaryFile;
}

void main() {
  group('SongTextCodec ZIP & filename sanitization', () {
    test('formats "Artist - Title.txt" and sanitizes OS-unsafe characters', () {
      expect(
        SongTextCodec.suggestedSongFilename(
          CustomSong(id: '1', artist: 'Pink Floyd', title: 'Wish You Were Here'),
        ),
        'Pink Floyd - Wish You Were Here.txt',
      );
      expect(
        SongTextCodec.suggestedSongFilename(
          CustomSong(
            id: '2',
            artist: 'AC/DC: Live?',
            title: 'Back*In\\Black|2026..."',
          ),
        ),
        'AC DC Live - Back In Black 2026.txt',
      );
      expect(
        SongTextCodec.suggestedSongFilename(
          CustomSong(id: '3', title: 'Untitled Jam'),
        ),
        'Untitled Jam.txt',
      );
      expect(
        SongTextCodec.suggestedSongFilename(
          CustomSong(id: '4', title: 'CON'),
        ),
        'CON_song.txt',
      );
    });

    test(
      'exports and re-imports ZIP with metadata tags, deduplicated names, and macOS junk filtering',
      () {
        final songs = [
          CustomSong(
            id: 's1',
            artist: 'Pink Floyd',
            title: 'Wish You Were Here',
            content: '[Em7]So, so you think you can [G]tell',
            chordsNotation: ChordsNotation.english,
            key: 'G',
            language: 'en',
            folder: 'Campfire',
            metadata: const {
              'tempo_bpm': 62,
              'metre': '4/4',
              'strumming_pattern': 'D-DU-UDU',
              'capo': 2,
              'comment': 'Acoustic intro',
              'author': 'Waters/Gilmour',
            },
          ),
          // Duplicate Artist + Title to verify (2) deduplication.
          CustomSong(
            id: 's2',
            artist: 'Pink Floyd',
            title: 'Wish You Were Here',
            content: '[Em]Alternate arrangement',
            chordsNotation: ChordsNotation.german,
          ),
        ];

        final zipBytes = SongTextCodec.exportSongsZip(songs);
        expect(SongTextCodec.isZipBytes(zipBytes), isTrue);

        final archive = ZipDecoder().decodeBytes(zipBytes);
        final names = archive.map((e) => e.name).toList();
        expect(names, [
          'Pink Floyd - Wish You Were Here.txt',
          'Pink Floyd - Wish You Were Here (2).txt',
        ]);

        // Inject macOS junk + a plain headerless "Artist - Title.txt" inside a subfolder.
        archive.addFile(
          ArchiveFile(
            '__MACOSX/._Pink Floyd - Wish You Were Here.txt',
            4,
            [0, 1, 2, 3],
          ),
        );
        final plainBytes = utf8.encode('[C]Plain lyrics line');
        archive.addFile(
          ArchiveFile(
            'Acoustic/Bob Dylan - Knockin on Heavens Door.txt',
            plainBytes.length,
            plainBytes,
          ),
        );
        final mixedZip = Uint8List.fromList(ZipEncoder().encode(archive));

        var counter = 0;
        final imported = SongTextCodec.importSongsZip(
          mixedZip,
          idGenerator: () => 'imp_${++counter}',
        );
        expect(imported.length, 3);

        final first = imported[0];
        expect(first.artist, 'Pink Floyd');
        expect(first.title, 'Wish You Were Here');
        expect(first.key, 'G');
        expect(first.language, 'en');
        expect(first.folder, 'Campfire');
        expect(first.tempoBpm, 62);
        expect(first.metre, '4/4');
        expect(first.strummingPattern, 'D-DU-UDU');
        expect(first.metadata['capo'], 2);
        expect(first.comment, 'Acoustic intro');
        expect(first.author, 'Waters/Gilmour');
        expect(first.content, '[Em7]So, so you think you can [G]tell');

        final third = imported[2];
        expect(third.artist, 'Bob Dylan');
        expect(third.title, 'Knockin on Heavens Door');
        expect(third.folder, 'Acoustic');
        expect(third.content, '[C]Plain lyrics line');
      },
    );
  });

  testWidgets(
    'CustomSongsScreen supports multi-select ZIP export, ZIP import, and bulk delete with tombstones',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final bridge = _CapturingFileBridge();

      await userStore.upsertCustomSong(
        CustomSong(
          id: 'song-a',
          artist: 'Artist A',
          title: 'Alpha Song',
          content: '[C]Alpha lyrics',
          chordsNotation: ChordsNotation.english,
          updateTimeMs: 1000,
        ),
      );
      await userStore.upsertCustomSong(
        CustomSong(
          id: 'song-b',
          artist: 'Artist B',
          title: 'Beta Song',
          content: '[G]Beta lyrics',
          chordsNotation: ChordsNotation.english,
          updateTimeMs: 2000,
        ),
      );
      await userStore.upsertCustomSong(
        CustomSong(
          id: 'song-c',
          artist: 'Artist C',
          title: 'Gamma Song',
          content: '[Am]Gamma lyrics',
          chordsNotation: ChordsNotation.english,
          updateTimeMs: 3000,
        ),
      );

      final router = createAppRouter(initialLocation: AppRoutes.customSongs);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            platformBridgeProvider.overrideWithValue(bridge),
            appRouterProvider.overrideWithValue(router),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Alpha Song'), findsOneWidget);
      expect(find.text('Beta Song'), findsOneWidget);
      expect(find.text('Gamma Song'), findsOneWidget);

      // 1. Long-press Alpha Song to enter multi-select, then tap Beta Song too.
      await tester.longPress(find.text('Alpha Song'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      await tester.tap(find.text('Beta Song'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);

      // 2. Export selected 2 songs to ZIP.
      await tester.tap(find.byTooltip('Export selected as ZIP'));
      await tester.pumpAndSettle();
      expect(bridge.savedBinaryName, endsWith('.zip'));
      expect(bridge.savedBinaryMimeType, 'application/zip');
      expect(bridge.savedBinaryBytes, isNotNull);

      final exportedArchive = ZipDecoder().decodeBytes(bridge.savedBinaryBytes!);
      final exportedNames = exportedArchive.map((e) => e.name).toSet();
      expect(exportedNames, {
        'Artist A - Alpha Song.txt',
        'Artist B - Beta Song.txt',
      });

      // 3. Re-enter selection via overflow menu, select Alpha & Beta, and bulk delete.
      await tester.tap(find.byTooltip('Import or export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select songs'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Alpha Song'));
      await tester.tap(find.text('Beta Song'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete selected'));
      await tester.pumpAndSettle();
      expect(find.text('Delete 2 selected songs?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Alpha Song'), findsNothing);
      expect(find.text('Beta Song'), findsNothing);
      expect(find.text('Gamma Song'), findsOneWidget);

      final syncState = await userStore.getCrossTrackSyncState();
      expect(syncState.localTrash.keys, containsAll(['song-a', 'song-b']));

      // 4. Import the exported ZIP back and verify both songs return.
      bridge.nextPickedBinaryFile = PickedBinaryFile(
        name: 'my-songs.zip',
        bytes: bridge.savedBinaryBytes!,
      );
      await tester.tap(find.byTooltip('Import or export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import from ZIP (.zip)'));
      await tester.pumpAndSettle();

      expect(find.text('Alpha Song'), findsOneWidget);
      expect(find.text('Beta Song'), findsOneWidget);
      expect(find.text('Gamma Song'), findsOneWidget);
      expect((await userStore.getCustomSongs()).length, 3);
    },
  );
}
