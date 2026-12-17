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
import 'package:songbook/features/shares/legacy_share_codec.dart';
import 'package:songbook/features/shares/share_service.dart';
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

void main() {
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
  });
}
