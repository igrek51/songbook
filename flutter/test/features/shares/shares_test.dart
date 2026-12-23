import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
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
import 'package:songbook/features/catalog/catalog_search_engine.dart';
import 'package:songbook/features/settings/backup_service.dart';
import 'package:songbook/features/shares/legacy_share_codec.dart';
import 'package:songbook/features/shares/qr_code_dialog.dart';
import 'package:songbook/features/shares/sb1_share_codec.dart';
import 'package:songbook/features/shares/share_screens.dart';
import 'package:songbook/features/shares/share_service.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _MockShareAdapter implements HttpClientAdapter {
  _MockShareAdapter(this.handler);

  final Future<(int, Map<String, Object?>)> Function(RequestOptions opts)
  handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body) = await handler(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _MockRawAdapter implements HttpClientAdapter {
  _MockRawAdapter(this.handler);

  final Future<(int, String, String)> Function(RequestOptions opts) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body, contentType) = await handler(options);
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeShareCapableBridge extends NoopPlatformBridge {
  @override
  bool get supportsNativeFilePicker => true;

  @override
  Future<bool> shareText({required String text, String? subject}) async => true;
}

void _expectValidQrStructure(QrMatrix matrix) {
  final n = matrix.size;
  expect(n, 17 + 4 * matrix.version);
  expect(matrix.maskPattern, inInclusiveRange(0, 7));

  // Verify 3 finder patterns (7x7) and separators.
  void checkFinder(int top, int left) {
    for (var dr = 0; dr < 7; dr++) {
      for (var dc = 0; dc < 7; dc++) {
        final expectedDark =
            dr == 0 ||
            dr == 6 ||
            dc == 0 ||
            dc == 6 ||
            (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4);
        expect(
          matrix.isDark(top + dr, left + dc),
          expectedDark,
          reason: 'Finder mismatch at (${top + dr}, ${left + dc})',
        );
      }
    }
  }

  checkFinder(0, 0);
  checkFinder(0, n - 7);
  checkFinder(n - 7, 0);

  // Verify timing patterns (row 6 and column 6).
  for (var i = 8; i < n - 8; i++) {
    expect(matrix.isDark(6, i), i.isEven, reason: 'Row timing at $i');
    expect(matrix.isDark(i, 6), i.isEven, reason: 'Col timing at $i');
  }

  // Verify dark module at (4 * version + 9, 8).
  expect(matrix.isDark(4 * matrix.version + 9, 8), isTrue);

  // Verify format info Copy 1 == Copy 2 and valid BCH(15,5) with ECC Level M.
  const copy1Coords = <(int, int)>[
    (8, 0),
    (8, 1),
    (8, 2),
    (8, 3),
    (8, 4),
    (8, 5),
    (8, 7),
    (8, 8),
    (7, 8),
    (5, 8),
    (4, 8),
    (3, 8),
    (2, 8),
    (1, 8),
    (0, 8),
  ];
  var fmt1 = 0;
  for (var i = 0; i < 15; i++) {
    final (r, c) = copy1Coords[i];
    fmt1 = (fmt1 << 1) | (matrix.isDark(r, c) ? 1 : 0);
  }
  var fmt2 = 0;
  for (var i = 0; i < 7; i++) {
    fmt2 = (fmt2 << 1) | (matrix.isDark(n - 1 - i, 8) ? 1 : 0);
  }
  for (var i = 0; i < 8; i++) {
    fmt2 = (fmt2 << 1) | (matrix.isDark(8, n - 8 + i) ? 1 : 0);
  }
  expect(fmt1, fmt2);

  final unmaskedFmt = fmt1 ^ 0x5412;
  // Upper 2 bits of 5-bit payload are ECC level (00 = Level M).
  expect((unmaskedFmt >> 13) & 0x3, 0);
  // Lower 3 bits of 5-bit payload match selected mask pattern.
  expect((unmaskedFmt >> 10) & 0x7, matrix.maskPattern);
  // BCH(15, 5) remainder must be 0.
  var rem = unmaskedFmt;
  for (var i = 14; i >= 10; i--) {
    if ((rem & (1 << i)) != 0) rem ^= 0x537 << (i - 10);
  }
  expect(rem, 0);
}

void main() {
  group('QrMatrix (pure-Dart ISO/IEC 18004)', () {
    test('encodes short, medium, and long URLs with valid structure and determinism', () {
      const shortPayload = 'Hi';
      final mShort = QrMatrix.encode(shortPayload);
      expect(mShort.version, 1);
      expect(mShort.size, 21);
      _expectValidQrStructure(mShort);

      // Deterministic across repeated calls.
      final mShort2 = QrMatrix.encode(shortPayload);
      for (var r = 0; r < mShort.size; r++) {
        for (var c = 0; c < mShort.size; c++) {
          expect(mShort.isDark(r, c), mShort2.isDark(r, c));
        }
      }

      // Typical SongCast / Share URLs (35-39 bytes -> Version 3, 29x29).
      final mCastUrl = QrMatrix.encode('https://songbook.igrek.dev/c/809102');
      expect(mCastUrl.version, 3);
      expect(mCastUrl.size, 29);
      _expectValidQrStructure(mCastUrl);

      final mShareUrl = QrMatrix.encode(
        'https://songbook.igrek.dev/s/pl12345678',
      );
      expect(mShareUrl.version, 3);
      expect(mShareUrl.size, 29);
      _expectValidQrStructure(mShareUrl);

      // Medium URL (75 bytes -> Version 5, 37x37).
      final mediumUrl =
          'https://songbook.igrek.dev/s/${'a' * 46}';
      final mMedium = QrMatrix.encode(mediumUrl);
      expect(mMedium.version, 5);
      expect(mMedium.size, 37);
      _expectValidQrStructure(mMedium);

      // Long URL (130 bytes -> Version 8, 49x49) with Version Info bits.
      final longUrl = 'https://songbook.igrek.dev/s/${'x' * 101}';
      final mLong = QrMatrix.encode(longUrl);
      expect(mLong.version, 8);
      expect(mLong.size, 49);
      _expectValidQrStructure(mLong);
      var verBl = 0;
      var verTr = 0;
      for (var i = 0; i < 18; i++) {
        final a = mLong.size - 11 + (i % 3);
        final b = i ~/ 3;
        if (mLong.isDark(a, b)) verBl |= 1 << i;
        if (mLong.isDark(b, a)) verTr |= 1 << i;
      }
      expect(verBl, 0x085BC); // ISO 18004 Table D.1 for Version 8.
      expect(verTr, 0x085BC);

      // Max-capacity Version 10 payload (213 bytes -> 57x57, 16-bit char count).
      final maxPayload = 'a' * QrMatrix.maxByteCapacity;
      final mMax = QrMatrix.encode(maxPayload);
      expect(mMax.version, 10);
      expect(mMax.size, 57);
      _expectValidQrStructure(mMax);
      var ver10 = 0;
      for (var i = 0; i < 18; i++) {
        final a = mMax.size - 11 + (i % 3);
        final b = i ~/ 3;
        if (mMax.isDark(a, b)) ver10 |= 1 << i;
      }
      expect(ver10, 0x0A4D3); // ISO 18004 Table D.1 for Version 10.

      // Multi-byte UTF-8 Polish text.
      final mPolish = QrMatrix.encode('Żółta Łódź');
      expect(mPolish.version, 2); // 15 UTF-8 bytes > V1 capacity (14 bytes).
      _expectValidQrStructure(mPolish);

      // Exceeding max capacity throws ArgumentError.
      expect(
        () => QrMatrix.encode('a' * (QrMatrix.maxByteCapacity + 1)),
        throwsArgumentError,
      );
    });
  });

  group('LegacyShareCodec (/song?d=)', () {
    test('round-trips legacy gzipped protobuf payload with UTF-8 Polish text', () {
      const original = LegacySharedSong(
        title: 'Żółta Łódź',
        artist: 'Zespół Testowy',
        content: '[a]Słowa piosenki [G]z akordami',
        chordsNotation: ChordsNotation.german,
      );

      final encoded = LegacyShareCodec.encode(original);
      expect(encoded, isNot(contains('+')));
      expect(encoded, isNot(contains('/')));
      expect(encoded, isNot(contains('=')));

      final decoded = LegacyShareCodec.decode(encoded);
      expect(decoded.title, original.title);
      expect(decoded.artist, original.artist);
      expect(decoded.content, original.content);
      expect(decoded.chordsNotation, ChordsNotation.german);

      final directUri = Uri.parse('https://songbook.igrek.dev/song?d=$encoded');
      expect(LegacyShareCodec.extractEncodedParam(directUri), encoded);

      final wrappedUri = Uri.parse(
        'https://songbookapp.page.link/?link=${Uri.encodeQueryComponent('https://songbook.igrek.dev/song?d=$encoded')}',
      );
      expect(LegacyShareCodec.extractEncodedParam(wrappedUri), encoded);

      // Malformed negative varint length must throw FormatException (not RangeError).
      // Tag 1 (wire type 2 = length-delimited -> 0x0a), followed by negative varint (-1 in 10 bytes).
      final malformedProto = Uint8List.fromList([
        0x0a,
        0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01,
      ]);
      final gz = const GZipEncoder().encode(malformedProto);
      final encodedBad = base64Url.encode(gz).replaceAll('=', '');
      expect(
        () => LegacyShareCodec.decode(encodedBad),
        throwsFormatException,
      );
    });
  });

  group('Sb1ShareCodec & Deep Link Parsing', () {
    test('encodes and decodes custom song, public song, and mixed playlist deterministically', () {
      final pubSong = Song(
        id: 'pub-uuid-1',
        title: 'Official Classic',
        artists: const [Artist(id: 'a1', name: 'The Band')],
        versions: [
          SongVersion(
            id: 'v1',
            songId: 'pub-uuid-1',
            versionNumber: 1,
            content: '[G]Official lyrics',
          ),
        ],
      );
      final custom1 = CustomSong(
        id: 'local-uuid-aaa',
        title: 'My Campfire Tune',
        artist: 'Me',
        content: '[C]Hello [G]world',
        chordsNotation: ChordsNotation.english,
        language: 'en',
        createTimeMs: 1000,
        updateTimeMs: 2000,
        metadata: const {'tempo_bpm': 110, 'capo': 2},
      );
      // Same musical content with different local UUID and timestamps -> identical hash & SB1 code.
      final custom1Clone = CustomSong(
        id: 'local-uuid-bbb',
        title: 'My Campfire Tune',
        artist: 'Me',
        content: '[C]Hello [G]world\r\n'.trimRight(),
        chordsNotation: ChordsNotation.english,
        language: 'EN',
        createTimeMs: 99999,
        updateTimeMs: 99999,
        metadata: const {'capo': 2, 'tempo_bpm': 110},
      );

      final encA = Sb1ShareCodec.encodeCustomSong(custom1);
      final encB = Sb1ShareCodec.encodeCustomSong(custom1Clone);
      expect(encA.code, startsWith('SB1:'));
      expect(encA.contentHash, encB.contentHash);
      expect(encA.code, encB.code);

      final decodedSong = Sb1ShareCodec.decode(encA.code);
      expect(decodedSong.kind, Sb1PayloadKind.customSong);
      expect(decodedSong.customSong!.title, 'My Campfire Tune');
      expect(decodedSong.customSong!.artist, 'Me');
      expect(decodedSong.customSong!.content, '[C]Hello [G]world');
      expect(decodedSong.customSong!.contentHash, encA.contentHash);

      // Playlist encoding & deterministic hashing
      final pl1 = Playlist(
        id: 'pl-1',
        name: 'Campfire Set',
        songs: const [
          SongRef(songId: 'pub-uuid-1', isCustom: false),
          SongRef(songId: 'local-uuid-aaa', isCustom: true),
        ],
      );
      final pl2 = Playlist(
        id: 'pl-different-local-id',
        name: 'Campfire Set',
        songs: const [
          SongRef(songId: 'pub-uuid-1', isCustom: false),
          SongRef(songId: 'local-uuid-bbb', isCustom: true),
        ],
      );
      final encPl1 = Sb1ShareCodec.encodePlaylist(
        pl1,
        publicSongs: [pubSong],
        customSongs: [custom1],
      );
      final encPl2 = Sb1ShareCodec.encodePlaylist(
        pl2,
        publicSongs: [pubSong],
        customSongs: [custom1Clone],
      );
      expect(encPl1.contentHash, encPl2.contentHash);
      expect(encPl1.code, encPl2.code);
      expect(
        Sb1ShareCodec.hashLocalPlaylist(
          pl2,
          customById: {'local-uuid-bbb': custom1Clone},
        ),
        encPl1.contentHash,
      );

      final decodedPl = Sb1ShareCodec.decode(encPl1.code);
      expect(decodedPl.kind, Sb1PayloadKind.playlist);
      expect(decodedPl.playlistName, 'Campfire Set');
      expect(decodedPl.playlistItems, hasLength(2));
      expect(decodedPl.playlistItems[0].isCustom, isFalse);
      expect(decodedPl.playlistItems[0].catalogSongId, 'pub-uuid-1');
      expect(decodedPl.playlistItems[1].isCustom, isTrue);
      expect(decodedPl.playlistItems[1].customSong!.title, 'My Campfire Tune');

      // Deep link parser handles /s2/, /s#SB1:..., and raw SB1:...
      expect(
        parseSongbookDeepLink(
          'https://songbook.igrek.dev/s2/1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
        ),
        '/s2/1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
      );
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/s#${encA.code}'),
        '/s?d=${Uri.encodeQueryComponent(encA.code)}',
      );
      expect(
        parseSongbookDeepLink(encA.code),
        '/s?d=${Uri.encodeQueryComponent(encA.code)}',
      );
    });
  });

  group('Stateless ShareService (Drive /s2/ + /s#SB1: fallback)', () {
    test('reuses identical Google Drive file ID for unchanged song and uploads new file after edit', () async {
      final kv = InMemorySecureKvStore();
      await kv.write('songbook.drive.access_token', 'fake-access-token');
      await kv.write(
        'songbook.drive.expires_at_ms',
        '${DateTime.now().millisecondsSinceEpoch + 3600000}',
      );

      final storedByHash = <String, String>{};
      var uploadCount = 0;
      var permissionCalls = 0;

      final driveDio = Dio();
      driveDio.httpClientAdapter = _MockShareAdapter((opts) async {
        // Folder & hash lookups
        if (opts.method == 'GET' &&
            opts.uri.toString().startsWith('https://www.googleapis.com/drive/v3/files')) {
          final q = (opts.queryParameters['q'] ?? '').toString();
          if (q.contains('songbook_share_hash')) {
            for (final entry in storedByHash.entries) {
              if (q.contains(entry.key)) {
                return (200, {
                  'files': [
                    {'id': entry.value, 'name': 'reused.sb1', 'mimeType': 'text/plain'},
                  ],
                });
              }
            }
            return (200, {'files': <Object?>[]});
          }
          if (q.contains('shares_folder')) {
            return (200, {
              'files': [
                {'id': 'shares-folder-1', 'name': 'Shares'},
              ],
            });
          }
          return (200, {'files': <Object?>[]});
        }
        // Multipart upload
        if (opts.method == 'POST' &&
            opts.uri.toString().startsWith('https://www.googleapis.com/upload/drive/v3/files')) {
          uploadCount++;
          final rawBody = opts.data.toString();
          final hashMatch = RegExp(r'"songbook_share_hash":"([a-f0-9]+)"').firstMatch(rawBody);
          final fileId = '1DriveFileIdShare000000000000000$uploadCount';
          if (hashMatch != null) {
            storedByHash[hashMatch.group(1)!] = fileId;
          }
          return (200, {'id': fileId, 'name': 'share.sb1'});
        }
        // Permissions anyone/reader
        if (opts.method == 'POST' && opts.uri.path.endsWith('/permissions')) {
          permissionCalls++;
          return (200, {'id': 'anyoneWithLink'});
        }
        throw StateError('Unexpected Drive call: ${opts.method} ${opts.uri}');
      });

      final apiDio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      final driveClient = DriveBackupClient(kv: kv, dio: driveDio, apiDio: apiDio);
      final service = ShareService(apiDio: apiDio, driveClient: driveClient);

      final song = CustomSong(
        id: 'c1',
        title: 'Acoustic Ballad',
        artist: 'Me',
        content: '[Am]First version',
      );

      final first = await service.shareCustomSong(song);
      final second = await service.shareCustomSong(song);

      expect(first.isDriveShortLink, isTrue);
      expect(first.url, 'https://songbook.igrek.dev/s2/1DriveFileIdShare0000000000000001');
      // Unchanged content MUST reuse the exact same URL and not upload a second file!
      expect(second.url, first.url);
      expect(uploadCount, 1);
      expect(permissionCalls, 2);

      // Editing song content produces a new hash & new Drive share file.
      final edited = song.copyWith(content: '[Am]Updated second verse');
      final third = await service.shareCustomSong(edited);
      expect(third.url, 'https://songbook.igrek.dev/s2/1DriveFileIdShare0000000000000002');
      expect(third.url, isNot(first.url));
      expect(uploadCount, 2);
    });

    test('falls back to self-contained /s#SB1:... when not signed into Google Drive', () async {
      final kv = InMemorySecureKvStore();
      final apiDio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      final driveClient = DriveBackupClient(kv: kv, apiDio: apiDio);
      final service = ShareService(apiDio: apiDio, driveClient: driveClient);

      final song = CustomSong(
        id: 'c1',
        title: 'Offline Song',
        artist: 'Solo',
        content: '[C]No Drive needed',
      );
      final created = await service.shareCustomSong(song);
      expect(created.isDriveShortLink, isFalse);
      expect(created.url, startsWith('https://songbook.igrek.dev/s#SB1:'));
      expect(created.sb1Code, startsWith('SB1:'));

      // Offline decode round-trip
      final resolved = await service.resolveSb1Payload(
        created.sb1Code,
        publicSongs: const [],
      );
      expect(resolved.isSong, isTrue);
      expect(resolved.song!.title, 'Offline Song');
      expect(resolved.song!.content, '[C]No Drive needed');
    });

    test('resolves /s2/<fileId> via stateless API relay when direct fetch fails', () async {
      final song = CustomSong(
        id: 'c9',
        title: 'Relay Song',
        artist: 'Drive User',
        content: '[G]Fetched via relay',
      );
      final encoded = Sb1ShareCodec.encodeCustomSong(song);
      const fileId = '1AbCdEfGhIjKlMnOpQrStUvWxYz012345';

      final failingRawDio = Dio();
      failingRawDio.httpClientAdapter = _MockShareAdapter((opts) async {
        throw DioException(requestOptions: opts);
      });

      final apiDio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      apiDio.httpClientAdapter = _MockShareAdapter((opts) async {
        if (opts.path == '/drive/public/$fileId') {
          return (200, {'file_id': fileId, 'payload': encoded.code});
        }
        throw StateError('Unexpected ${opts.path}');
      });

      final service = ShareService(
        apiDio: apiDio,
        driveClient: DriveBackupClient(kv: InMemorySecureKvStore(), apiDio: apiDio),
        rawDio: failingRawDio,
      );
      final resolved = await service.resolveDriveShare(
        fileId,
        publicSongs: const [],
      );
      expect(resolved.isDriveBacked, isTrue);
      expect(resolved.song!.title, 'Relay Song');
      expect(resolved.song!.content, '[G]Fetched via relay');
    });
  });

  testWidgets('SharedResourceScreen decodes legacy /song?d= link and saves to My Songs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);

    final encoded = LegacyShareCodec.encode(
      const LegacySharedSong(
        title: 'Legacy Tune',
        artist: 'Old Friend',
        content: '[G]Hello from legacy share',
      ),
    );
    final router = createAppRouter(initialLocation: '/song?d=$encoded');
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

    expect(find.text('Legacy Tune'), findsOneWidget);
    expect(find.text('Old Friend'), findsOneWidget);
    // Opens full-fledged SongPreviewScreen with Autoscroll, Transpose, hamburger drawer, and no separate "Save to My Songs" banner.
    expect(find.text('Save to My Songs'), findsNothing);
    expect(find.byTooltip('Transpose'), findsOneWidget);
    expect(find.byTooltip('Autoscroll'), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);

    // Song info reports Source: Ephemeral.
    await tester.tap(find.text('Legacy Tune'));
    await tester.pumpAndSettle();
    expect(find.text('Song info'), findsOneWidget);
    expect(find.text('Source'), findsOneWidget);
    expect(find.text('Ephemeral'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Normal 3-dot menu offers "Save a personal copy" (no Edit/Delete/Propose for unsaved ephemeral song).
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Edit song'), findsNothing);
    expect(find.text('Delete song'), findsNothing);
    expect(find.text('Save a personal copy'), findsOneWidget);
    await tester.tap(find.text('Save a personal copy'));
    await tester.pumpAndSettle();

    final saved = await DriftUserDataStore(db).getCustomSongs();
    expect(saved.single.title, 'Legacy Tune');
  });

  testWidgets('SharedResourceScreen detects already-saved custom song & playlist by content hash and deduplicates on save', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);

    // Seed one official song + one ALREADY SAVED local custom song.
    final pubSong = Song(
      id: 'pub-official-1',
      title: 'Official Anthem',
      artists: const [Artist(id: 'ar1', name: 'Rockers')],
      versions: [
        SongVersion(
          id: 'v1',
          songId: 'pub-official-1',
          versionNumber: 1,
          content: '[E]Official chorus',
        ),
      ],
    );
    await catalogStore.upsertSongs([pubSong]);

    final existingCustom = CustomSong(
      id: 'local-existing-custom-id',
      title: 'Already Mine',
      artist: 'Me',
      content: '[C]Already saved locally',
    );
    await userStore.upsertCustomSong(existingCustom);

    final newCustom = CustomSong(
      id: 'sender-only-id',
      title: 'Brand New Song',
      artist: 'Friend',
      content: '[G]Brand new lyrics',
    );
    final sharedPlaylist = Playlist(
      id: 'sender-pl-id',
      name: 'Mixed Campfire',
      songs: const [
        SongRef(songId: 'pub-official-1', isCustom: false),
        SongRef(songId: 'local-existing-custom-id', isCustom: true),
        SongRef(songId: 'sender-only-id', isCustom: true),
      ],
    );
    final encodedPl = Sb1ShareCodec.encodePlaylist(
      sharedPlaylist,
      publicSongs: [pubSong],
      customSongs: [existingCustom, newCustom],
    );

    final router = createAppRouter(
      initialLocation: '/s?d=${Uri.encodeQueryComponent(encodedPl.code)}',
    );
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

    expect(find.text('Mixed Campfire'), findsOneWidget);
    expect(find.text('Playlist: Mixed Campfire'), findsNothing);
    expect(find.text('3 songs'), findsOneWidget);
    expect(find.text('Official Anthem'), findsOneWidget);
    expect(find.text('Already Mine'), findsOneWidget);
    expect(find.text('Brand New Song'), findsOneWidget);

    // Shared playlist renders inside the full Songbook shell chrome:
    // unified top bar, hamburger drawer, bottom NavigationBar / NavigationRail with Playlists focused, and 3-dot menus.
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsNWidgets(3));
    final hasRail = find.byType(NavigationRail).evaluate().isNotEmpty;
    final hasNavBar = find.byType(NavigationBar).evaluate().isNotEmpty;
    expect(hasRail || hasNavBar, isTrue);
    if (hasRail) {
      expect(
        tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
        3,
      );
    } else {
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3,
      );
    }

    // Hamburger menu opens the full SongbookDrawer.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    Navigator.of(tester.element(find.byType(Drawer))).pop();
    await tester.pumpAndSettle();

    // Tapping a shared custom song opens full SongPreviewScreen with Ephemeral source & playlist nav bar.
    await tester.tap(find.text('Brand New Song'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Autoscroll'), findsOneWidget);
    expect(find.byTooltip('Transpose'), findsOneWidget);
    expect(find.text('Mixed Campfire · 3 / 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // Saving playlist locally must reuse existingCustom without duplicating it!
    await tester.tap(find.text('Save Playlist'));
    await tester.pumpAndSettle();

    final savedCustoms = await userStore.getCustomSongs();
    expect(savedCustoms, hasLength(2));
    expect(
      savedCustoms.map((c) => c.title).toSet(),
      {'Already Mine', 'Brand New Song'},
    );
    final savedPlaylists = await userStore.getPlaylists();
    expect(savedPlaylists.single.name, 'Mixed Campfire');
    expect(savedPlaylists.single.songs, hasLength(3));
    expect(savedPlaylists.single.songs[1].songId, 'local-existing-custom-id');

    // Playlist button immediately detects it is now saved by content hash!
    expect(find.text('Already saved · Open'), findsOneWidget);
  });

  testWidgets('Create share dialog shows only Close, Copy link, and Share (no Copy SB1 or QR code)', (
    tester,
  ) async {
    final kv = InMemorySecureKvStore();
    await kv.write('songbook.drive.access_token', 'tok');
    await kv.write(
      'songbook.drive.expires_at_ms',
      '${DateTime.now().millisecondsSinceEpoch + 3600000}',
    );
    final driveDio = Dio();
    driveDio.httpClientAdapter = _MockShareAdapter((opts) async {
      if (opts.method == 'GET') {
        return (200, {
          'files': [
            {
              'id': '1DriveShortFileId00000000000000001',
              'name': 'share.sb1',
              'mimeType': 'text/plain',
            },
          ],
        });
      }
      return (200, {'id': 'anyoneWithLink'});
    });
    final apiDio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    final shareService = ShareService(
      apiDio: apiDio,
      driveClient: DriveBackupClient(kv: kv, dio: driveDio, apiDio: apiDio),
    );

    final songItem = SongListItem.fromCustom(
      CustomSong(
        id: 'c1',
        title: 'Campfire Blues',
        artist: 'Me',
        content: '[G]Sing along',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shareServiceProvider.overrideWithValue(shareService),
          platformBridgeProvider.overrideWithValue(_FakeShareCapableBridge()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => FilledButton(
                onPressed: () => showShareSongDialog(context, ref, songItem),
                child: const Text('Trigger Share'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger Share'));
    await tester.pumpAndSettle();

    expect(find.text('Copy SB1'), findsNothing);
    expect(find.text('QR code'), findsNothing);
    expect(find.text('Close'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
  });

  testWidgets('PlaylistsScreen 3-dot menu exposes Share option', (tester) async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);

    final custom = CustomSong(
      id: 'c1',
      title: 'Campfire Tune',
      content: '[C]Hello',
    );
    await userStore.upsertCustomSong(custom);
    await userStore.upsertPlaylist(
      Playlist(
        id: 'pl-evening',
        name: 'Evening Jam',
        songs: const [SongRef(songId: 'c1', isCustom: true)],
      ),
    );

    final router = createAppRouter(initialLocation: '/playlists');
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

    expect(find.text('Evening Jam'), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOneWidget);

    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Share "Evening Jam"'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
  });

  testWidgets('SharedResourceScreen supports transpose, per-row saved state, Open snackbar, and playlist prev/next', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);

    final track1 = CustomSong(
      id: 's1',
      title: 'First Track',
      artist: 'Band A',
      content: '[G]Verse one\n[C]Chorus one',
    );
    final track2 = CustomSong(
      id: 's2',
      title: 'Second Track',
      artist: 'Band B',
      content: '[Am]Verse two\n[F]Chorus two',
    );
    final missingPub = Song(
      id: 'missing-pub-id',
      title: 'Missing Official',
    );
    final encodedPl = Sb1ShareCodec.encodePlaylist(
      Playlist(
        id: 'pl1',
        name: 'Campfire Set',
        songs: const [
          SongRef(songId: 's1', isCustom: true),
          SongRef(songId: 'missing-pub-id', isCustom: false),
          SongRef(songId: 's2', isCustom: true),
        ],
      ),
      publicSongs: [missingPub],
      customSongs: [track1, track2],
    );

    const fileId = '1PlMultiDriveId000000000000000000';
    final apiDio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    apiDio.httpClientAdapter = _MockShareAdapter((opts) async {
      if (opts.path == '/drive/public/$fileId') {
        return (200, {'file_id': fileId, 'payload': encodedPl.code});
      }
      return (404, {'error': 'not_found'});
    });
    final failingRawDio = Dio();
    failingRawDio.httpClientAdapter = _MockShareAdapter((opts) async {
      throw DioException(requestOptions: opts);
    });

    final router = createAppRouter(initialLocation: '/s2/$fileId');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
          catalogSeedLoaderProvider.overrideWithValue(
            _NoopSeedLoader(catalogStore),
          ),
          shareServiceProvider.overrideWithValue(
            ShareService(
              apiDio: apiDio,
              driveClient: DriveBackupClient(
                kv: InMemorySecureKvStore(),
                apiDio: apiDio,
              ),
              rawDio: failingRawDio,
            ),
          ),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Save first track from playlist row's 3-dot context menu -> shows Edit snackbar and switches menu to Open in My Songs.
    expect(find.byIcon(Icons.more_vert), findsNWidgets(2));
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    expect(find.text('Save a personal copy'), findsOneWidget);
    await tester.tap(find.text('Save a personal copy'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold)),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    // Re-opening the 3-dot menu for Track 1 detects it is already saved in My Songs.
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    expect(find.text('Open in My Songs'), findsOneWidget);
    Navigator.of(tester.element(find.text('Open in My Songs'))).pop();
    await tester.pumpAndSettle();

    // Open Track 1 preview -> shows normal full SongPreviewScreen with Prev/Next bar skipping unavailable entry.
    await tester.tap(find.text('First Track'));
    await tester.pumpAndSettle();
    expect(find.text('Campfire Set · 1 / 2'), findsOneWidget);
    expect(find.text('Next: Second Track'), findsOneWidget);

    // Open Transpose panel and transpose by +1.
    await tester.tap(find.byTooltip('Transpose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+1'));
    await tester.pumpAndSettle();
    expect(find.text('+1'), findsWidgets);

    // Close transpose bar so playlist nav bar is visible, then advance to Track 2.
    await tester.tap(find.byTooltip('Close transpose panel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next song in playlist'));
    await tester.pumpAndSettle();

    expect(find.text('Second Track'), findsOneWidget);
    expect(find.text('Campfire Set · 2 / 2'), findsOneWidget);

    // Transposition was reset to 0 on track switch (shown in header pill + center button).
    await tester.tap(find.byTooltip('Transpose'));
    await tester.pumpAndSettle();
    expect(find.text('0'), findsNWidgets(2));

    // Go back to Track 1 via Previous button.
    await tester.tap(find.byTooltip('Close transpose panel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous song in playlist'));
    await tester.pumpAndSettle();
    expect(find.text('First Track'), findsOneWidget);
  });

  testWidgets(
    'My Songs 3-dot menu offers Share link and redirects to Settings Sync & Data with snackbar when Google Drive is not connected',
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
          id: 'my-share-song',
          title: 'My Custom Ballad',
          artist: 'Me',
          content: '[G]Acoustic [C]chords',
        ),
      );

      final kv = InMemorySecureKvStore();
      final apiDio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      final driveClient = DriveBackupClient(kv: kv, apiDio: apiDio);
      addTearDown(driveClient.dispose);
      final shareService = ShareService(
        apiDio: apiDio,
        driveClient: driveClient,
      );

      final router = createAppRouter(initialLocation: AppRoutes.customSongs);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            catalogStoreProvider.overrideWithValue(catalogStore),
            userDataStoreProvider.overrideWithValue(userStore),
            secureKvStoreProvider.overrideWithValue(kv),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            driveBackupClientProvider.overrideWithValue(driveClient),
            shareServiceProvider.overrideWithValue(shareService),
            appRouterProvider.overrideWithValue(router),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('My Custom Ballad'), findsOneWidget);
      await tester.tap(find.byTooltip('Song options'));
      await tester.pumpAndSettle();

      expect(find.text('Share link'), findsOneWidget);
      expect(find.text('Song info'), findsOneWidget);

      await tester.tap(find.text('Share link'));
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        AppRoutes.settings,
      );
      expect(
        find.text('Connect Google Drive in Sync & Data to share custom songs.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Settings > Sync & Data lists Google Drive Shared resources with type, date, name and supports revoking',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final kv = InMemorySecureKvStore();

      final legacySongSb1 = Sb1ShareCodec.encodeCustomSong(
        CustomSong(
          id: 'legacy-1',
          title: 'Legacy Shared Song',
          artist: 'Old Host',
          content: '[Em]Legacy content',
        ),
      ).code;

      final driveFiles = <Map<String, Object?>>[
        {
          'id': 'share-pl-001',
          'name': 'Evening_Set_aabbccddeeff.sb1',
          'mimeType': 'text/plain',
          'createdTime': '2026-12-20T14:15:00Z',
          'modifiedTime': '2026-12-20T14:15:00Z',
          'appProperties': {
            'songbook_role': 'public_share',
            'songbook_share_type': 'playlist',
            'songbook_share_name': 'Evening Set',
          },
        },
        {
          'id': 'share-song-002',
          'name': 'Legacy_Shared_Song_112233445566.sb1',
          'mimeType': 'text/plain',
          'createdTime': '2026-12-19T09:00:00Z',
          'modifiedTime': '2026-12-19T09:00:00Z',
          'appProperties': {
            'songbook_role': 'public_share',
          },
        },
      ];
      final revokedIds = <String>[];

      final driveDio = Dio();
      driveDio.httpClientAdapter = _MockRawAdapter((opts) async {
        if (opts.method == 'GET' &&
            opts.uri.toString().contains('/drive/v3/files') &&
            opts.queryParameters['alt'] == 'media') {
          return (200, legacySongSb1, 'text/plain');
        }
        if (opts.method == 'GET' &&
            opts.uri.toString().contains('/drive/v3/files')) {
          return (
            200,
            jsonEncode({'files': driveFiles}),
            'application/json',
          );
        }
        if (opts.method == 'DELETE' &&
            opts.uri.toString().contains('/drive/v3/files/')) {
          final id = opts.uri.pathSegments.last;
          revokedIds.add(id);
          driveFiles.removeWhere((f) => f['id'] == id);
          return (204, '', 'text/plain');
        }
        throw StateError('Unexpected Drive call: ${opts.method} ${opts.uri}');
      });

      final apiDio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      apiDio.httpClientAdapter = _MockRawAdapter((opts) async {
        if (opts.path.contains('/drive/oauth/config')) {
          return (
            200,
            jsonEncode({'enabled': true, 'client_id': 'test-client'}),
            'application/json',
          );
        }
        return (200, jsonEncode(const <String, Object?>{}), 'application/json');
      });

      final driveClient = DriveBackupClient(
        kv: kv,
        dio: driveDio,
        apiDio: apiDio,
        clientId: 'test-client',
      );
      addTearDown(driveClient.dispose);
      await driveClient.storeAccessTokenDirectly(
        accessToken: 'ya29.test-token',
      );
      final shareService = ShareService(
        apiDio: apiDio,
        driveClient: driveClient,
      );

      final router = createAppRouter(
        initialLocation: '${AppRoutes.settings}?category=backup',
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            catalogStoreProvider.overrideWithValue(catalogStore),
            userDataStoreProvider.overrideWithValue(userStore),
            secureKvStoreProvider.overrideWithValue(kv),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            driveBackupClientProvider.overrideWithValue(driveClient),
            shareServiceProvider.overrideWithValue(shareService),
            appRouterProvider.overrideWithValue(router),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      final sharedTile = find.byKey(
        const ValueKey<String>('settings_manage_shared_resources_tile'),
      );
      await tester.scrollUntilVisible(
        sharedTile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(sharedTile, findsOneWidget);

      await tester.tap(sharedTile);
      await tester.pumpAndSettle();

      // Displays both shares with exact name, type (Playlist / Song), and creation date!
      expect(find.text('Evening Set'), findsOneWidget);
      expect(find.textContaining('Playlist · 2026-12-20'), findsOneWidget);
      expect(find.text('Legacy Shared Song'), findsOneWidget);
      expect(find.textContaining('Song · 2026-12-19'), findsOneWidget);

      // Revoke the playlist share.
      await tester.tap(
        find.byKey(const ValueKey<String>('revoke_share_share-pl-001')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Revoke share?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Revoke'));
      await tester.pumpAndSettle();

      expect(revokedIds, ['share-pl-001']);
      expect(find.text('Evening Set'), findsNothing);
      expect(find.text('Legacy Shared Song'), findsOneWidget);
      expect(
        find.text('Revoked share for "Evening Set"'),
        findsOneWidget,
      );
    },
  );

  group('Bounded share decompression guards', () {
    test('Sb1ShareCodec and LegacyShareCodec reject decompression bombs and oversized inputs', () {
      // 4 MiB of zeros compresses to only a few kilobytes (classic zip/deflate bomb).
      final bombRaw = Uint8List(4 * 1024 * 1024);

      final zlibBomb = const ZLibEncoder().encode(bombRaw, level: 9);
      expect(zlibBomb.length, lessThan(20 * 1024));
      final sb1Bomb =
          'SB1:${base64UrlEncode(zlibBomb).replaceAll('=', '')}';
      expect(() => Sb1ShareCodec.decode(sb1Bomb), throwsFormatException);

      final gzipBomb = const GZipEncoder().encode(bombRaw);
      expect(gzipBomb.length, lessThan(20 * 1024));
      final legacyBomb = base64Encode(gzipBomb)
          .replaceAll('+', '.')
          .replaceAll('/', '_')
          .replaceAll('=', '-');
      expect(() => LegacyShareCodec.decode(legacyBomb), throwsFormatException);

      // Multi-member gzip bomb (three 1 MiB members = 3 MiB total > 2 MiB limit).
      final oneMb = Uint8List(1024 * 1024);
      final singleMember = const GZipEncoder().encode(oneMb);
      final multiMember = Uint8List.fromList([
        ...singleMember,
        ...singleMember,
        ...singleMember,
      ]);
      final legacyMultiBomb = base64Encode(multiMember)
          .replaceAll('+', '.')
          .replaceAll('/', '_')
          .replaceAll('=', '-');
      expect(
        () => LegacyShareCodec.decode(legacyMultiBomb),
        throwsFormatException,
      );

      // Oversized encoded string rejected before base64 decoding.
      final oversized = 'A' * (LegacyShareCodec.maxEncodedChars + 10);
      expect(() => Sb1ShareCodec.decode('SB1:$oversized'), throwsFormatException);
      expect(() => LegacyShareCodec.decode(oversized), throwsFormatException);

      // Corrupted checksum fails cleanly with FormatException.
      final validZlib = List<int>.from(
        const ZLibEncoder().encode(utf8.encode('{"v":1,"t":"ps","id":"abc"}')),
      );
      validZlib[validZlib.length - 1] ^= 0xff;
      final badChecksumSb1 =
          'SB1:${base64UrlEncode(validZlib).replaceAll('=', '')}';
      expect(() => Sb1ShareCodec.decode(badChecksumSb1), throwsFormatException);
    });
  });
}
