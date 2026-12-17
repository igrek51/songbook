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
import 'package:songbook/features/shares/legacy_share_codec.dart';
import 'package:songbook/features/shares/qr_code_dialog.dart';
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

  group('ShareService (/api/v2/shares)', () {
    test('resolving shared custom song leaves catalogSongId null', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockShareAdapter((opts) async {
        if (opts.path == '/shares/custshort') {
          return (200, {
            'type': 'song',
            'short_id': 'custshort',
            'song': {
              'id': 'share-row-uuid-999',
              'title': 'My Shared Custom Song',
              'artist': 'Me',
              'content': '[Am]Custom lyrics',
            },
          });
        }
        throw StateError('Unexpected ${opts.path}');
      });
      final service = ShareService(dio);
      final resolved = await service.resolveShare('custshort');
      expect(resolved.song, isNotNull);
      expect(resolved.song!.catalogSongId, isNull);
      expect(resolved.song!.title, 'My Shared Custom Song');
    });
    test('uploads deduplicated custom songs once when sharing a mixed playlist', () async {
      var songShareCalls = 0;
      List<Object?>? sentPlaylistEntries;

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockShareAdapter((opts) async {
        if (opts.path == '/shares/songs') {
          songShareCalls++;
          return (201, {
            'id': 'share-song-$songShareCalls',
            'short_id': 'songshort$songShareCalls',
            'type': 'song',
            'url': 'https://songbook.igrek.dev/s/songshort$songShareCalls',
            'expires_at': '2026-12-30T12:00:00Z',
          });
        }
        if (opts.path == '/shares/playlists') {
          final body = opts.data as Map<String, Object?>;
          sentPlaylistEntries = body['entries'] as List<Object?>;
          return (201, {
            'id': 'share-pl-1',
            'short_id': 'pl12345678',
            'type': 'playlist',
            'url': 'https://songbook.igrek.dev/s/pl12345678',
            'expires_at': '2026-12-30T12:00:00Z',
          });
        }
        throw StateError('Unexpected ${opts.path}');
      });

      final service = ShareService(dio);
      final playlist = Playlist(
        id: 'p1',
        name: 'Campfire',
        songs: const [
          SongRef(songId: 'pub-1', isCustom: false),
          SongRef(songId: 'cust-1', isCustom: true),
          SongRef(songId: 'cust-1', isCustom: true), // duplicate custom ref
        ],
      );

      final created = await service.sharePlaylist(
        playlist,
        publicSongs: [
          Song(
            id: 'pub-1',
            title: 'Official Song',
            versions: [
              SongVersion(
                id: 'v1',
                songId: 'pub-1',
                versionNumber: 1,
                content: '[G]Hi',
              ),
            ],
          ),
        ],
        customSongs: [
          CustomSong(id: 'cust-1', title: 'My Tune', content: '[C]La la'),
        ],
      );

      expect(created.shortId, 'pl12345678');
      expect(songShareCalls, 1);
      expect(sentPlaylistEntries, hasLength(3));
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
    await tester.tap(find.text('Save to My Songs'));
    await tester.pumpAndSettle();

    final saved = await DriftUserDataStore(db).getCustomSongs();
    expect(saved.single.title, 'Legacy Tune');
  });

  testWidgets('SharedResourceScreen resolves shared playlist with unavailable entries and saves locally', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);

    final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    dio.httpClientAdapter = _MockShareAdapter((opts) async {
      if (opts.path == '/shares/pl12345678') {
        return (200, {
          'type': 'playlist',
          'song': null,
          'playlist': {
            'short_id': 'pl12345678',
            'type': 'playlist',
            'name': 'Shared Set',
            'expires_at': '2026-12-30T12:00:00Z',
            'entries': [
              {
                'type': 'shared_song',
                'song': {
                  'title': 'Guest Acoustic',
                  'artists': [
                    {'name': 'Friend'},
                  ],
                  'versions': [
                    {
                      'version_number': 1,
                      'content': '[C]Hello world',
                      'metadata': {'chords_notation': 3},
                    },
                  ],
                },
              },
              {
                'type': 'shared_song',
                'short_id': 'expired001',
                'unavailable': true,
              },
            ],
          },
        });
      }
      throw StateError('Unexpected ${opts.path}');
    });

    final router = createAppRouter(initialLocation: '/s/pl12345678');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
          catalogSeedLoaderProvider.overrideWithValue(
            _NoopSeedLoader(catalogStore),
          ),
          shareServiceProvider.overrideWithValue(ShareService(dio)),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shared Set'), findsOneWidget);
    expect(find.text('Guest Acoustic'), findsOneWidget);
    expect(find.text('Unavailable song'), findsOneWidget);

    await tester.tap(find.text('Save Playlist'));
    await tester.pumpAndSettle();

    final userStore = DriftUserDataStore(db);
    expect((await userStore.getPlaylists()).single.name, 'Shared Set');
    expect((await userStore.getCustomSongs()).single.title, 'Guest Acoustic');
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('Create share dialog hides redundant Share when unsupported and opens QR code dialog', (
    tester,
  ) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    dio.httpClientAdapter = _MockShareAdapter((opts) async {
      if (opts.path == '/shares/songs') {
        return (201, {
          'id': 'share-1',
          'short_id': 'abc12345',
          'type': 'song',
          'url': 'https://songbook.igrek.dev/s/abc12345',
        });
      }
      throw StateError('Unexpected ${opts.path}');
    });

    final songItem = SongListItem.fromCustom(
      CustomSong(
        id: 'c1',
        title: 'Campfire Blues',
        artist: 'Me',
        content: '[G]Sing along',
      ),
    );

    // 1. Platform without native share (NoopPlatformBridge): no redundant Share button.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shareServiceProvider.overrideWithValue(ShareService(dio)),
          platformBridgeProvider.overrideWithValue(NoopPlatformBridge()),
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

    expect(find.text('QR code'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.text('Share'), findsNothing);

    await tester.tap(find.text('QR code'));
    await tester.pumpAndSettle();
    expect(find.byType(QrCodeWidget), findsOneWidget);

    // 2. Platform with native share: shows QR code, Copy link, and Share.
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('native-share-scope'),
        overrides: [
          shareServiceProvider.overrideWithValue(ShareService(dio)),
          platformBridgeProvider.overrideWithValue(_FakeShareCapableBridge()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => FilledButton(
                onPressed: () => showShareSongDialog(context, ref, songItem),
                child: const Text('Trigger Native Share'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger Native Share'));
    await tester.pumpAndSettle();

    expect(find.text('QR code'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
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

    final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    dio.httpClientAdapter = _MockShareAdapter((opts) async {
      if (opts.path == '/shares/plmulti') {
        return (200, {
          'type': 'playlist',
          'song': null,
          'playlist': {
            'short_id': 'plmulti',
            'type': 'playlist',
            'name': 'Campfire Set',
            'expires_at': '2026-12-30T12:00:00Z',
            'entries': [
              {
                'type': 'shared_song',
                'short_id': 's1',
                'song': {
                  'title': 'First Track',
                  'artists': [
                    {'name': 'Band A'},
                  ],
                  'versions': [
                    {
                      'version_number': 1,
                      'content': '[G]Verse one\n[C]Chorus one',
                      'metadata': {'chords_notation': 3},
                    },
                  ],
                },
              },
              {
                'type': 'shared_song',
                'short_id': 'expired001',
                'unavailable': true,
              },
              {
                'type': 'shared_song',
                'short_id': 's2',
                'song': {
                  'title': 'Second Track',
                  'artists': [
                    {'name': 'Band B'},
                  ],
                  'versions': [
                    {
                      'version_number': 1,
                      'content': '[Am]Verse two\n[F]Chorus two',
                      'metadata': {'chords_notation': 3},
                    },
                  ],
                },
              },
            ],
          },
        });
      }
      throw StateError('Unexpected ${opts.path}');
    });

    final router = createAppRouter(initialLocation: '/s/plmulti');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
          catalogSeedLoaderProvider.overrideWithValue(
            _NoopSeedLoader(catalogStore),
          ),
          shareServiceProvider.overrideWithValue(ShareService(dio)),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Save first track from playlist row -> switches icon to Icons.check + shows Open action.
    expect(find.byIcon(Icons.save_alt), findsNWidgets(2));
    await tester.tap(find.byIcon(Icons.save_alt).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold)),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    // Open Track 1 preview -> shows Prev/Next bar skipping unavailable entry.
    await tester.tap(find.text('First Track'));
    await tester.pumpAndSettle();
    expect(find.text('Campfire Set · 1 / 2'), findsOneWidget);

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
}
