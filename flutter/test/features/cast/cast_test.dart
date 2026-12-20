import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/cast/cast_controller.dart';
import 'package:songbook/features/cast/cast_preview_bar.dart';
import 'package:songbook/features/cast/cast_service.dart';
import 'package:songbook/features/shares/qr_code_dialog.dart';
import 'package:songbook/platform/secure_kv.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _FakeWebSocketSink implements WebSocketSink {
  final StreamController<Object?> _controller = StreamController<Object?>();
  bool closed = false;

  @override
  void add(Object? data) => _controller.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _controller.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<Object?> stream) => _controller.addStream(stream);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    closed = true;
    await _controller.close();
  }

  @override
  Future<void> get done => _controller.done;
}

class _FakeWebSocketChannel implements WebSocketChannel {
  _FakeWebSocketChannel(this.incoming);

  final StreamController<Object?> incoming;
  // ignore: close_sinks
  final _FakeWebSocketSink _sink = _FakeWebSocketSink();

  @override
  int? get closeCode => _sink.closed ? 1000 : null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  WebSocketSink get sink => _sink;

  @override
  Stream<Object?> get stream => incoming.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockCastAdapter implements HttpClientAdapter {
  _MockCastAdapter(this.handler);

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
  test('CastController connects raw WS, resyncs on events, reconnects on drop, and saves cast playlist locally', () async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    var currentIndex = 0;
    var wsConnectCount = 0;
    var activeWs = StreamController<Object?>.broadcast();

    Map<String, Object?> sessionJson() => {
      'short_id': '809102',
      'create_timestamp': 1700000000,
      'update_timestamp': 1700000010 + currentIndex,
      'ttl': 3600,
      'members': [
        {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
        {'public_member_id': 'guest-1', 'name': 'Spectator', 'type': 'guest'},
      ],
      'song': {
        'id': currentIndex == 0 ? 's1' : 's2',
        'chosen_by': 'owner-1',
        'title': currentIndex == 0 ? 'Track One' : 'Track Two',
        'artist': 'Band',
        'content': '[G]Lyrics track $currentIndex',
        'chords_notation_id': 3,
        'metadata': {'key': 'G'},
      },
      'playlist': {
        'name': 'Live Set',
        'playlist_short_id': 'pl12345678',
        'current_index': currentIndex,
        'songs': [
          {
            'id': 's1',
            'title': 'Track One',
            'artist': 'Band',
            'content': '[G]Lyrics track 0',
            'chords_notation_id': 3,
          },
          {
            'id': 's2',
            'title': 'Track Two',
            'artist': 'Band',
            'content': '[C]Lyrics track 1',
            'chords_notation_id': 3,
          },
        ],
      },
      'scroll': {'view_start': 2.0, 'view_end': 12.0, 'mode': 1},
      'chat_messages': <Object?>[],
      'song_transposition': 2,
    };

    final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    dio.httpClientAdapter = _MockCastAdapter((opts) async {
      if (opts.path == '/cast/809102/join') {
        return (200, {
          'short_id': '809102',
          'public_member_id': 'guest-1',
          'member_name': 'Spectator',
          'rejoined': false,
        });
      }
      if (opts.path == '/cast/809102') {
        return (200, sessionJson());
      }
      if (opts.path == '/cast/809102/drop') {
        return (200, const <String, Object?>{});
      }
      throw StateError('Unexpected ${opts.method} ${opts.path}');
    });

    final castService = CastService(
      dio: dio,
      webSocketConnector: (uri) {
        expect(uri.toString(), 'wss://songbook.igrek.dev/api/v2/cast/809102/events/ws');
        wsConnectCount++;
        activeWs = StreamController<Object?>.broadcast();
        return _FakeWebSocketChannel(activeWs);
      },
    );

    final container = ProviderContainer(
      overrides: [
        songbookDatabaseProvider.overrideWithValue(db),
        secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
        catalogSeedLoaderProvider.overrideWithValue(
          _NoopSeedLoader(DriftCatalogStore(db)),
        ),
        castServiceProvider.overrideWithValue(castService),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(castControllerProvider.notifier);
    final joined = await notifier.joinRoom('809102', memberName: 'Spectator');
    expect(joined, isTrue);
    expect(wsConnectCount, 1);
    expect(container.read(castControllerProvider).isSpectator, isTrue);
    expect(container.read(castControllerProvider).session?.song?.title, 'Track One');

    // Heartbeat ping keeps connection alive without unnecessary refetch.
    activeWs.add('ping');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      container.read(castControllerProvider).status,
      CastConnectionStatus.connected,
    );

    // Server emits PlaylistPositionChangedEvent -> triggers authoritative resync!
    currentIndex = 1;
    activeWs.add(
      jsonEncode({
        'type': 'PlaylistPositionChangedEvent',
        'data': const <String, Object?>{},
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(container.read(castControllerProvider).session?.song?.title, 'Track Two');
    expect(container.read(castControllerProvider).session?.playlist?.currentIndex, 1);

    // Spectator saves the shared Cast playlist locally.
    final savedPl = await notifier.saveCastPlaylistLocally();
    expect(savedPl?.name, 'Live Set');
    final userStore = DriftUserDataStore(db);
    expect((await userStore.getPlaylists()).single.songs.length, 2);
    expect((await userStore.getCustomSongs()).length, 2);

    // Simulated disconnect schedules reconnect.
    await activeWs.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      container.read(castControllerProvider).status,
      CastConnectionStatus.reconnecting,
    );

    await notifier.leaveRoom();
    expect(container.read(castControllerProvider).isInRoom, isFalse);
  });

  testWidgets('SongCast hub starts a room, displays live queue, and opens live preview with docked Cast bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final wsController = StreamController<Object?>.broadcast();
    addTearDown(wsController.close);

    final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    dio.httpClientAdapter = _MockCastAdapter((opts) async {
      if (opts.path == '/cast') {
        return (200, {
          'short_id': '554433',
          'public_member_id': 'owner-1',
          'member_name': 'Host',
          'rejoined': false,
        });
      }
      if (opts.path == '/cast/554433') {
        return (200, {
          'short_id': '554433',
          'create_timestamp': 1700000000,
          'update_timestamp': 1700000010,
          'ttl': 3600,
          'members': [
            {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
          ],
          'song': {
            'id': 's1',
            'chosen_by': 'owner-1',
            'title': 'Cast Acoustic Jam',
            'artist': 'Friends',
            'content': '[G]Playing live [C]together',
            'chords_notation_id': 3,
          },
          'playlist': {
            'name': 'Jam Queue',
            'current_index': 0,
            'songs': [
              {
                'id': 's1',
                'title': 'Cast Acoustic Jam',
                'artist': 'Friends',
                'content': '[G]Playing live [C]together',
                'chords_notation_id': 3,
              },
            ],
          },
          'scroll': null,
          'chat_messages': <Object?>[],
          'song_transposition': 0,
        });
      }
      if (opts.path == '/cast/554433/drop') {
        return (200, const <String, Object?>{});
      }
      throw StateError('Unexpected ${opts.path}');
    });

    final castService = CastService(
      dio: dio,
      webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
    );
    final router = createAppRouter(initialLocation: AppRoutes.cast);
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
          catalogSeedLoaderProvider.overrideWithValue(
            _NoopSeedLoader(catalogStore),
          ),
          castServiceProvider.overrideWithValue(castService),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Start a Cast room'), findsOneWidget);
    expect(find.text('Join by 6-digit code'), findsOneWidget);

    await tester.tap(find.text('Start presenting'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Room #554433'), findsOneWidget);
    expect(find.text('Cast Acoustic Jam'), findsOneWidget);

    // Open Now Playing in SongPreviewScreen -> shows docked Cast panel!
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('SongCast #554433'), findsOneWidget);
    expect(find.text('Queue (1)'), findsOneWidget);

    // Open shared Queue sheet from docked bar.
    await tester.tap(find.text('Queue (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Jam Queue'), findsOneWidget);
  });

  test('CastController disconnects cleanly on 404 expired room without looping', () async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    var roomExpired = false;
    final wsController = StreamController<Object?>.broadcast();
    addTearDown(wsController.close);

    final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    dio.httpClientAdapter = _MockCastAdapter((opts) async {
      if (opts.path == '/cast/776655/join') {
        return (200, {
          'short_id': '776655',
          'public_member_id': 'guest-404',
          'member_name': 'Guest',
          'rejoined': false,
        });
      }
      if (opts.path == '/cast/776655') {
        if (roomExpired) {
          return (404, {'code': 'not_found', 'detail': 'Room expired'});
        }
        return (200, {
          'short_id': '776655',
          'create_timestamp': 1700000000,
          'update_timestamp': 1700000001,
          'ttl': 3600,
          'members': [
            {'public_member_id': 'guest-404', 'name': 'Guest', 'type': 'guest'},
          ],
          'song': null,
          'playlist': null,
          'scroll': null,
          'chat_messages': <Object?>[],
          'song_transposition': 0,
        });
      }
      throw StateError('Unexpected ${opts.path}');
    });

    final castService = CastService(
      dio: dio,
      webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
    );
    final container = ProviderContainer(
      overrides: [
        songbookDatabaseProvider.overrideWithValue(db),
        secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
        castServiceProvider.overrideWithValue(castService),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(castControllerProvider.notifier);
    await controller.joinRoom('776655');
    expect(container.read(castControllerProvider).isInRoom, isTrue);

    roomExpired = true;
    await controller.refreshSession();

    final state = container.read(castControllerProvider);
    expect(state.isInRoom, isFalse);
    expect(state.status, CastConnectionStatus.disconnected);
    expect(state.error, 'This SongCast room has ended or expired.');
  });

  testWidgets('SongCast hub hides restore button when empty, confirms promotion, opens QR dialog, and shows chronological chat', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final wsController = StreamController<Object?>.broadcast();
    addTearDown(wsController.close);

    var promoteCalls = 0;
    final kv = InMemorySecureKvStore();

    final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    dio.httpClientAdapter = _MockCastAdapter((opts) async {
      if (opts.path == '/cast') {
        return (200, {
          'short_id': '809102',
          'public_member_id': 'owner-1',
          'member_name': 'Host',
          'rejoined': false,
        });
      }
      if (opts.path == '/cast/809102') {
        return (200, {
          'short_id': '809102',
          'create_timestamp': 1700000000,
          'update_timestamp': 1700000010,
          'ttl': 3600,
          'members': [
            {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
            {'public_member_id': 'guest-1', 'name': 'Alice', 'type': 'guest'},
          ],
          'song': null,
          'playlist': null,
          'scroll': null,
          'chat_messages': [
            for (var i = 1; i <= 7; i++)
              {
                'timestamp': 1700000000 + i,
                'author': 'Alice',
                'text': 'Chat msg $i',
              },
          ],
          'song_transposition': 0,
        });
      }
      if (opts.path == '/cast/809102/member/guest-1/promote') {
        promoteCalls++;
        return (200, const <String, Object?>{});
      }
      if (opts.path == '/cast/809102/drop') {
        return (200, const <String, Object?>{});
      }
      throw StateError('Unexpected ${opts.path}');
    });

    final castService = CastService(
      dio: dio,
      webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
    );
    final router = createAppRouter(initialLocation: AppRoutes.cast);
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(kv),
          catalogSeedLoaderProvider.overrideWithValue(
            _NoopSeedLoader(catalogStore),
          ),
          castServiceProvider.overrideWithValue(castService),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Fresh KV: Restore button is hidden!
    expect(find.textContaining('Restore'), findsNothing);

    // Start room -> shows large formatted room code, Share link, QR code.
    await tester.tap(find.text('Start presenting'));
    await tester.pumpAndSettle();

    expect(find.text('#809 102'), findsOneWidget);
    expect(find.text('Share link'), findsOneWidget);
    expect(find.text('QR code'), findsOneWidget);

    // Open QR code dialog.
    await tester.tap(find.text('QR code'));
    await tester.pumpAndSettle();
    expect(find.byType(QrCodeWidget), findsOneWidget);
    expect(
      find.text('https://songbook.igrek.dev/c/809102'),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Promote confirmation dialog: Cancel does NOT promote.
    await tester.tap(find.byIcon(Icons.upgrade));
    await tester.pumpAndSettle();
    expect(find.text('Promote to Presenter?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(promoteCalls, 0);

    // Confirming Promote DOES promote.
    await tester.tap(find.byIcon(Icons.upgrade));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Promote'));
    await tester.pumpAndSettle();
    expect(promoteCalls, 1);

    // Scroll to chat card and verify chronological order (oldest above newest, all 7 present).
    await tester.scrollUntilVisible(
      find.text('Room Chat'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Chat msg 7', findRichText: true), findsOneWidget);
    // Scroll chat list up to confirm oldest message is present too (not truncated to top 5).
    final chatListFinder = find.descendant(
      of: find.ancestor(
        of: find.text('Room Chat'),
        matching: find.byType(Card),
      ),
      matching: find.byType(Scrollable),
    );
    await tester.drag(chatListFinder.first, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chat msg 1', findRichText: true), findsOneWidget);

    // Leave room -> lobby now offers "Restore room #809102".
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.text('Restore room #809102'), findsOneWidget);
  });

  testWidgets('CastDockedPanel links header to hub, hides unused track buttons, labels Sync, and prevents duplicate spectator saves', (
    tester,
  ) async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final wsController = StreamController<Object?>.broadcast();
    addTearDown(wsController.close);

    var role = 'owner';
    final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
    dio.httpClientAdapter = _MockCastAdapter((opts) async {
      if (opts.path == '/cast') {
        return (200, {
          'short_id': '112233',
          'public_member_id': 'me-1',
          'member_name': 'Player',
          'rejoined': false,
        });
      }
      if (opts.path == '/cast/112233') {
        return (200, {
          'short_id': '112233',
          'create_timestamp': 1700000000,
          'update_timestamp': 1700000010,
          'ttl': 3600,
          'members': [
            {'public_member_id': 'me-1', 'name': 'Player', 'type': role},
          ],
          'song': {
            'id': 'song-99',
            'chosen_by': 'host-1',
            'title': 'Live Tune',
            'artist': 'Jam Band',
            'content': '[G]Hello live',
            'chords_notation_id': 3,
          },
          'playlist': null,
          'scroll': null,
          'chat_messages': <Object?>[],
          'song_transposition': 0,
        });
      }
      if (opts.path == '/cast/112233/drop') {
        return (200, const <String, Object?>{});
      }
      throw StateError('Unexpected ${opts.path}');
    });

    final castService = CastService(
      dio: dio,
      webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
    );

    var hubOpens = 0;
    late WidgetRef capturedRef;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
          catalogSeedLoaderProvider.overrideWithValue(
            _NoopSeedLoader(DriftCatalogStore(db)),
          ),
          castServiceProvider.overrideWithValue(castService),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return CastDockedPanel(
                  onClose: () {},
                  onOpenHub: () => hubOpens++,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Join as Presenter with NO playlist attached.
    await tester.runAsync(
      () => capturedRef.read(castControllerProvider.notifier).createRoom(),
    );
    await tester.pumpAndSettle();

    expect(find.text('SongCast #112233 · Presenter'), findsOneWidget);
    expect(find.byIcon(Icons.skip_previous), findsNothing);
    expect(find.byIcon(Icons.skip_next), findsNothing);
    expect(find.text('Sync:'), findsOneWidget);

    // Tapping header opens hub.
    await tester.tap(find.text('SongCast #112233 · Presenter'));
    await tester.pumpAndSettle();
    expect(hubOpens, 1);

    // Switch role to Spectator and refresh session.
    role = 'guest';
    await tester.runAsync(
      () => capturedRef.read(castControllerProvider.notifier).refreshSession(),
    );
    await tester.pumpAndSettle();

    expect(find.text('Save song'), findsOneWidget);
    await tester.tap(find.text('Save song'));
    await tester.pumpAndSettle();

    expect(find.text('Saved'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    // Attempting a second tap on disabled Saved button does not create duplicates.
    await tester.tap(find.text('Saved'), warnIfMissed: false);
    await tester.pumpAndSettle();

    final savedSongs = (await tester.runAsync(
      () => DriftUserDataStore(db).getCustomSongs(),
    ))!;
    expect(savedSongs, hasLength(1));
    expect(savedSongs.single.title, 'Live Tune');
  });

  testWidgets(
    'SongCast lobby reset button regenerates a new Adjective Animal display name',
    (tester) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final router = createAppRouter(initialLocation: AppRoutes.cast);
      addTearDown(router.dispose);

      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(DriftCatalogStore(db)),
            ),
            appRouterProvider.overrideWithValue(router),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SongbookApp();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fieldFinder = find.byKey(
        const ValueKey<String>('cast_display_name_field'),
      );
      final resetBtn = find.byKey(
        const ValueKey<String>('cast_reset_name_btn'),
      );
      expect(fieldFinder, findsOneWidget);
      expect(resetBtn, findsOneWidget);

      final initialName = tester
          .widget<TextField>(fieldFinder)
          .controller!
          .text
          .trim();
      expect(initialName.split(' '), hasLength(2));

      await tester.tap(resetBtn);
      await tester.pumpAndSettle();

      final regenerated = tester
          .widget<TextField>(fieldFinder)
          .controller!
          .text
          .trim();
      expect(regenerated.split(' '), hasLength(2));
      expect(regenerated, isNot(equals(initialName)));
      expect(capturedRef.read(castControllerProvider).memberName, regenerated);
    },
  );
}
