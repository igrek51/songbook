import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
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
import 'package:songbook/features/cast/cast_preview_bar.dart';
import 'package:songbook/features/cast/cast_service.dart';
import 'package:songbook/features/catalog/catalog_search_engine.dart';
import 'package:songbook/features/catalog/library_controller.dart';
import 'package:songbook/features/preview/lyrics_canvas.dart';
import 'package:songbook/features/preview/song_preview_screen.dart';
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

    expect(find.text('Start a SongCast room'), findsOneWidget);
    expect(find.text('Join by 6-digit code'), findsOneWidget);

    await tester.tap(find.text('Start presenting'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Room #554433'), findsOneWidget);
    expect(find.text('Cast Acoustic Jam'), findsOneWidget);

    // Open Now Playing in SongPreviewScreen -> SongCast panel starts hidden while
    // the integrated bottom Playlist Nav Bar is shown; tapping the SongCast icon
    // opens CastDockedPanel with Lobby button.
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byType(CastDockedPanel), findsNothing);
    expect(find.byKey(const ValueKey<String>('cast_playlist_nav_bar')), findsOneWidget);
    expect(find.text('Jam Queue · 1 / 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('preview_cast_action_btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('SongCast #554433'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cast_panel_lobby_btn')), findsOneWidget);
    expect(find.text('Lobby'), findsOneWidget);
    expect(find.textContaining('Queue ('), findsNothing);
    expect(find.byKey(const ValueKey<String>('cast_playlist_nav_bar')), findsOneWidget);

    // Open Transpose panel on live cast song with playlist bar visible:
    // Capo controls remain visible above (never hidden or overlaid by) the playlist bar.
    await tester.tap(find.byTooltip('Transpose'));
    await tester.pumpAndSettle();
    expect(find.text('Capo'), findsOneWidget);
    final capoY = tester.getTopLeft(find.text('Capo')).dy;
    final playlistBarY = tester
        .getTopLeft(find.byKey(const ValueKey<String>('cast_playlist_nav_bar')))
        .dy;
    expect(capoY, lessThan(playlistBarY));
    await tester.tap(find.byTooltip('Increase capo fret'));
    await tester.pumpAndSettle();
    expect(find.text('Fret 1'), findsOneWidget);
    expect(find.text('Capo 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Close transpose panel'));
    await tester.pumpAndSettle();

    // Open shared Queue sheet from the integrated Playlist Nav Bar.
    await tester.tap(find.text('Jam Queue · 1 / 1'));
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
            {
              'public_member_id': 'guest-1',
              'name': 'Alice',
              'type': promoteCalls > 0 ? 'owner' : 'guest',
            },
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

    // Start room -> shows large formatted room code, Copy link, QR code.
    await tester.tap(find.text('Start presenting'));
    await tester.pumpAndSettle();

    expect(find.text('#809 102'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.text('Share link'), findsNothing);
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

    // Promote confirmation dialog: Cancel does NOT promote, and copy explains multiple presenters.
    await tester.tap(find.byIcon(Icons.upgrade));
    await tester.pumpAndSettle();
    expect(find.text('Promote to Presenter?'), findsOneWidget);
    expect(find.textContaining('remain a Presenter'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(promoteCalls, 0);

    // Confirming Promote DOES promote Alice while keeping Host as Presenter too.
    await tester.tap(find.byIcon(Icons.upgrade));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Promote'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(promoteCalls, 1);
    expect(find.text('Room #809102 · Presenter'), findsOneWidget);
    expect(find.text('Host (you) · Presenter'), findsOneWidget);
    expect(find.text('Alice · Presenter'), findsOneWidget);
    expect(find.text('Alice is now a Presenter'), findsOneWidget);
    // Dismiss snackbar before scrolling chat.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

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

    // Explicit Leave asks for confirmation; Cancel keeps the room active.
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.text('Leave SongCast room?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('SongCast · #809102'), findsOneWidget);
    expect(await kv.read(kLastCastRoomKvKey), '809102');

    // Confirming Leave clears the saved previous room code and does NOT offer
    // "Restore room #809102".
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Leave'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('cast_restore_room_card')),
      findsNothing,
    );
    expect(find.text('Restore room #809102'), findsNothing);
    expect(await kv.read(kLastCastRoomKvKey), isNull);
    expect(
      find.byKey(const ValueKey<String>('cast_start_room_card')),
      findsOneWidget,
    );
  });

  testWidgets(
    'Failed SongCast restore shows Communication breakdown snackbar with DETAILS dialog and clipboard copy',
    (tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>?;
            copiedText = args?['text']?.toString();
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      // Simulate a previous room that was NOT explicitly left (e.g. app restart).
      final kv = InMemorySecureKvStore();
      await kv.write(kLastCastRoomKvKey, '556677');

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/rejoin') {
          return (404, {'error': 'No active previous session'});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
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

      expect(
        find.byKey(const ValueKey<String>('cast_restore_room_card')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('cast_restore_room_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Communication breakdown: No active previous session (HTTP 404)'),
        findsOneWidget,
      );
      expect(find.text('DETAILS'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('cast_restore_room_card')),
        findsNothing,
      );
      expect(await kv.read(kLastCastRoomKvKey), isNull);

      await tester.tap(find.text('DETAILS'));
      await tester.pumpAndSettle();

      final detailsTextWidget = tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('error_details_text')),
      );
      expect(detailsTextWidget.data, contains('ApiException'));
      expect(detailsTextWidget.data, contains('Status: 404'));
      expect(
        detailsTextWidget.data,
        contains('Context: Could not rejoin previous SongCast room'),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('error_details_copy_btn')),
      );
      await tester.pump();
      expect(copiedText, equals(detailsTextWidget.data));

      await tester.tap(
        find.byKey(const ValueKey<String>('error_details_close_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Error details'), findsNothing);
    },
  );

  test(
    'CastController.leaveRoom clears persisted last room key and bumps explicitLeaveSeq',
    () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final kv = InMemorySecureKvStore();
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/778899/join') {
          return (200, {
            'short_id': '778899',
            'public_member_id': 'm-1',
            'member_name': 'Tester',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/778899') {
          return (200, {
            'short_id': '778899',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000010,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'm-1', 'name': 'Tester', 'type': 'member'},
            ],
            'song': null,
            'playlist': null,
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/778899/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final castService = CastService(
        dio: dio,
        webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
      );
      final container = ProviderContainer(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(kv),
          castServiceProvider.overrideWithValue(castService),
        ],
      );
      addTearDown(container.dispose);

      await kv.write(kLastCastRoomKvKey, '778899');
      final ctrl = container.read(castControllerProvider.notifier);
      expect(await ctrl.joinRoom('778899'), isTrue);
      final beforeSeq = container.read(castControllerProvider).explicitLeaveSeq;

      await ctrl.leaveRoom();
      expect(await kv.read(kLastCastRoomKvKey), isNull);
      expect(
        container.read(castControllerProvider).explicitLeaveSeq,
        beforeSeq + 1,
      );
      expect(container.read(castControllerProvider).isInRoom, isFalse);
    },
  );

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

  testWidgets(
    'Spectator sending chat in SongCast hub does not reopen SongPreview, while a new presenter song still auto-opens',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      var currentSongId = 's1';
      var currentSongTitle = 'First Live Song';
      final chatMessages = <Map<String, Object?>>[
        {
          'timestamp': 1700000001,
          'author': 'Host',
          'text': 'Welcome everyone!',
        },
      ];

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/334455/join') {
          return (200, {
            'short_id': '334455',
            'public_member_id': 'guest-1',
            'member_name': 'Happy Panda',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/334455/chat') {
          final body = opts.data as Map<String, Object?>;
          chatMessages.add({
            'timestamp': 1700000010 + chatMessages.length,
            'author': 'Happy Panda',
            'text': body['text'],
          });
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/334455') {
          return (200, {
            'short_id': '334455',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
              {
                'public_member_id': 'guest-1',
                'name': 'Happy Panda',
                'type': 'guest',
              },
            ],
            'song': {
              'id': currentSongId,
              'chosen_by': 'owner-1',
              'title': currentSongTitle,
              'artist': 'Live Band',
              'content': '[G]Playing live',
              'chords_notation_id': 3,
            },
            'playlist': null,
            'scroll': null,
            'chat_messages': List<Map<String, Object?>>.from(chatMessages),
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/334455/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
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

      // Join room as spectator -> stays on SongCast Hub (does not auto-open SongPreview right away).
      await tester.enterText(
        find.widgetWithText(TextField, 'Room code'),
        '334455',
      );
      await tester.tap(find.text('Join'));
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        AppRoutes.cast,
      );
      expect(find.text('First Live Song'), findsOneWidget);
      // Spectator cannot clear Now Playing.
      expect(
        find.byKey(const ValueKey<String>('cast_clear_song_btn')),
        findsNothing,
      );
      // Historical chat on initial join must NOT show a snackbar.
      expect(find.byType(SnackBar), findsNothing);

      // Scroll to Room Chat and send a message as spectator.
      await tester.scrollUntilVisible(
        find.text('Room Chat'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final chatField = find.widgetWithText(
        TextField,
        'Send a message to the room...',
      );
      await tester.enterText(chatField, 'Hello from spectator!');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      // Must stay on SongCast hub (must NOT open SongPreview).
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        AppRoutes.cast,
      );
      expect(
        find.textContaining('Hello from spectator!', findRichText: true),
        findsOneWidget,
      );
      // Sender must NOT see a snackbar for their own chat message.
      expect(find.byType(SnackBar), findsNothing);

      // Presenter changes to a DIFFERENT song -> spectator auto-opens SongPreview.
      currentSongId = 's2';
      currentSongTitle = 'Second Live Song';
      wsController.add(
        jsonEncode({
          'type': 'SongSelectedEvent',
          'data': const <String, Object?>{},
        }),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '${AppRoutes.song}/cast/live',
      );
      expect(find.text('Second Live Song'), findsOneWidget);
    },
  );

  testWidgets(
    'Incoming SongCast chat from another member shows snackbar with OPEN action that opens SongCast hub',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      final chatMessages = <Map<String, Object?>>[
        {
          'timestamp': 1700000001,
          'author': 'Happy Panda',
          'text': 'Old message before join',
        },
      ];

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast') {
          return (200, {
            'short_id': '667788',
            'public_member_id': 'owner-1',
            'member_name': 'Host',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/667788') {
          return (200, {
            'short_id': '667788',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
              {
                'public_member_id': 'guest-1',
                'name': 'Happy Panda',
                'type': 'guest',
              },
            ],
            'song': {
              'id': 's1',
              'chosen_by': 'owner-1',
              'title': 'Campfire Tune',
              'artist': 'Friends',
              'content': '[G]Singing together',
              'chords_notation_id': 3,
            },
            'playlist': null,
            'scroll': null,
            'chat_messages': List<Map<String, Object?>>.from(chatMessages),
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/667788/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final castService = CastService(
        dio: dio,
        webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
      );
      final router = createAppRouter(initialLocation: AppRoutes.top);
      addTearDown(router.dispose);

      late WidgetRef capturedRef;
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
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SongbookApp();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Host creates room while browsing Top songs.
      await tester.runAsync(
        () => capturedRef
            .read(castControllerProvider.notifier)
            .createRoom(memberName: 'Host'),
      );
      await tester.pumpAndSettle();

      // Old message present at join does NOT show a snackbar.
      expect(find.byType(SnackBar), findsNothing);

      // Another member ("Happy Panda") sends "Hello!" -> WS event triggers resync.
      chatMessages.add({
        'timestamp': 1700000050,
        'author': 'Happy Panda',
        'text': 'Hello!',
      });
      await tester.runAsync(() async {
        wsController.add(
          jsonEncode({
            'type': 'ChatMessageEvent',
            'data': const <String, Object?>{},
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Happy Panda: Hello!'), findsOneWidget);
      expect(find.text('OPEN'), findsOneWidget);

      // Tapping OPEN navigates to SongCast hub.
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        AppRoutes.cast,
      );
    },
  );

  testWidgets(
    'Restoring SongCast room stays on Hub, shows Welcome back snackbar, and lets Presenter clear Now Playing',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      final kv = InMemorySecureKvStore();
      await kv.write(kLastCastRoomKvKey, '445566');

      var hasSong = true;
      var clearCalls = 0;

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/rejoin') {
          return (200, {
            'short_id': '445566',
            'public_member_id': 'owner-1',
            'member_name': 'Happy Panda',
            'rejoined': true,
          });
        }
        if (opts.path == '/cast/445566/song' && opts.method == 'DELETE') {
          clearCalls++;
          hasSong = false;
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/445566') {
          return (200, {
            'short_id': '445566',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': [
              {
                'public_member_id': 'owner-1',
                'name': 'Happy Panda',
                'type': 'owner',
              },
            ],
            'song': hasSong
                ? {
                    'id': 's1',
                    'chosen_by': 'owner-1',
                    'title': 'Campfire Classic',
                    'artist': 'Acoustic Duo',
                    'content': '[G]Playing live',
                    'chords_notation_id': 3,
                  }
                : null,
            'playlist': null,
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/445566/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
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

      // Tap Restore room -> stays on SongCast Hub and shows Welcome back snackbar.
      await tester.tap(
        find.byKey(const ValueKey<String>('cast_restore_room_btn')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        AppRoutes.cast,
      );
      expect(find.text('Welcome back, Happy Panda!'), findsOneWidget);
      expect(find.text('Campfire Classic'), findsOneWidget);

      // Presenter clears Now Playing -> song becomes empty.
      final clearBtn = find.byKey(const ValueKey<String>('cast_clear_song_btn'));
      expect(clearBtn, findsOneWidget);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      expect(clearCalls, 1);
      expect(find.text('Campfire Classic'), findsNothing);
      expect(clearBtn, findsNothing);
      expect(
        find.textContaining('Open any song from your catalog'),
        findsOneWidget,
      );
    },
  );

  test(
    'formatArrangedLineForCastSlide and buildSpectatorSlideSpans highlight mixed lyrics and chords',
    () {
      final mixedLine = LyricsLine(
        fragments: [
          LyricsFragment(
            text: 'Na szlak moich blizn poprowadź palec,',
            type: LyricsTextType.regularText,
          ),
          LyricsFragment(
            text: 'Dm Gm Bb A',
            type: LyricsTextType.chords,
          ),
        ],
      );
      final serialized = formatArrangedLineForCastSlide(mixedLine);
      expect(
        serialized,
        'Na szlak moich blizn poprowadź palec, [Dm Gm Bb A]',
      );

      const normalStyle = TextStyle(color: Colors.white);
      const chordStyle = TextStyle(
        color: Colors.red,
        fontWeight: FontWeight.bold,
      );

      final bracketedSpans = buildSpectatorSlideSpans(
        slideText: '[Bb (A)]\n$serialized',
        notation: ChordsNotation.german,
        normalStyle: normalStyle,
        chordStyle: chordStyle,
      ).whereType<TextSpan>().toList();

      expect(
        bracketedSpans.any((s) => s.text == 'Bb (A)' && s.style == chordStyle),
        isTrue,
      );
      expect(
        bracketedSpans.any(
          (s) =>
              s.text == 'Na szlak moich blizn poprowadź palec, ' &&
              s.style == normalStyle,
        ),
        isTrue,
      );
      expect(
        bracketedSpans.any(
          (s) => s.text == 'Dm Gm Bb A' && s.style == chordStyle,
        ),
        isTrue,
      );
      // No literal brackets leaked into rendered spans.
      expect(
        bracketedSpans.any((s) => (s.text ?? '').contains('[')),
        isFalse,
      );

      // Legacy unbracketed mixed line fallback still highlights trailing chords.
      final legacySpans = buildSpectatorSlideSpans(
        slideText: 'Na szlak moich blizn poprowadź palec, Dm Gm Bb A',
        notation: ChordsNotation.english,
        normalStyle: normalStyle,
        chordStyle: chordStyle,
      ).whereType<TextSpan>().toList();

      expect(
        legacySpans.any(
          (s) =>
              s.text == 'Na szlak moich blizn poprowadź palec, ' &&
              s.style == normalStyle,
        ),
        isTrue,
      );
      expect(
        legacySpans.any(
          (s) => s.text == 'Dm Gm Bb A' && s.style == chordStyle,
        ),
        isTrue,
      );

      // With showChords=false, chord tokens and chord-only lines are hidden.
      final hiddenChordSpans = buildSpectatorSlideSpans(
        slideText: '[Bb (A)]\n$serialized',
        notation: ChordsNotation.english,
        normalStyle: normalStyle,
        chordStyle: chordStyle,
        showChords: false,
      ).whereType<TextSpan>().toList();
      final hiddenText = hiddenChordSpans.map((s) => s.text ?? '').join();
      expect(hiddenText, 'Na szlak moich blizn poprowadź palec,');
      expect(hiddenChordSpans.every((s) => s.style != chordStyle), isTrue);

      // Empty slide text produces empty spans.
      expect(
        buildSpectatorSlideSpans(
          slideText: '',
          notation: ChordsNotation.english,
          normalStyle: normalStyle,
          chordStyle: chordStyle,
        ),
        isEmpty,
      );
    },
  );

  test(
    'LyricsCanvasController centers presenter slide focus window vertically, snaps box to lines, and keeps indicator fixed',
    () {
      final ctrl = LyricsCanvasController();
      addTearDown(ctrl.dispose);

      // Normal scroll mode on a short 5-line song (140px < 600px viewport):
      ctrl.updateLayoutMetrics(
        viewportSize: const Size(400, 600),
        fontSize: 20,
        lineHeightPx: 28,
        totalLines: 5,
        contentMaxWidthPx: 0,
      );
      expect(ctrl.contentTopPaddingPx, 2.0);
      expect(ctrl.maxScrollY, 0.0);

      // Presenter 2-line slide mode: focus window (2 * 28 = 56px) is centered
      // at (600 - 56) / 2 = 272px, and presenter can scroll all 5 lines through it.
      ctrl.updateLayoutMetrics(
        viewportSize: const Size(400, 600),
        fontSize: 20,
        lineHeightPx: 28,
        totalLines: 5,
        contentMaxWidthPx: 0,
        slideWindowLines: 2,
      );
      expect(ctrl.contentTopPaddingPx, 272.0);
      expect(ctrl.maxScrollY, 4 * 28.0);
      // Unsnapped horizontal catch indicator sits midway through line 0 of centered zone.
      expect(ctrl.slideFocusIndicatorY, 272.0 + 14.0);
      expect(ctrl.focusedSlideStartLineIndex(5), 0);
      expect(ctrl.snappedSlideBoxTop(5), 272.0);

      // Scroll 10px (< half lineHeight=14): still snaps to line 0 (actual y=262), indicator stays fixed at 286.
      ctrl.scrollByPixels(dy: 10);
      expect(ctrl.slideFocusIndicatorY, 286.0);
      expect(ctrl.focusedSlideStartLineIndex(5), 0);
      expect(ctrl.snappedSlideBoxTop(5), 262.0);

      // Scroll 5px more (total 15px > half lineHeight=14): snaps cleanly to line 1 (actual y=285), indicator stays fixed at 286.
      ctrl.scrollByPixels(dy: 5);
      expect(ctrl.slideFocusIndicatorY, 286.0);
      expect(ctrl.focusedSlideStartLineIndex(5), 1);
      expect(ctrl.snappedSlideBoxTop(5), 285.0);
    },
  );

  testWidgets(
    'Spectator Full lyrics / Slide view toggle lives in bottom CastDockedPanel and highlights mixed slide chords',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      var scrollModeId = 3; // slides2
      var visibleText =
          '[Bb (A)]\nNa szlak moich blizn poprowadź palec, [Dm Gm Bb A]';

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/243875/join') {
          return (200, {
            'short_id': '243875',
            'public_member_id': 'guest-1',
            'member_name': 'Spectator',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/243875') {
          return (200, {
            'short_id': '243875',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
              {
                'public_member_id': 'guest-1',
                'name': 'Spectator',
                'type': 'guest',
              },
            ],
            'song': {
              'id': 's-wolf',
              'chosen_by': 'owner-1',
              'title': 'Wilcza Zamieć',
              'artist': 'Wiedźmin',
              'content':
                  '[Bb (A)]\n'
                  'Na szlak moich blizn poprowadź palec, [Dm Gm Bb A]\n'
                  'By nasze drogi spleść gwiazdom na przekór. [Dm G C A]',
              'chords_notation_id': 3,
            },
            'playlist': null,
            'scroll': {
              'view_start': 0.0,
              'view_end': 2.0,
              'visible_text': visibleText,
              'mode': scrollModeId,
            },
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/243875/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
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

      // Join room as spectator, then open the live song from Now Playing.
      await tester.enterText(
        find.widgetWithText(TextField, 'Room code'),
        '243875',
      );
      await tester.tap(find.text('Join'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Slide view is active; SongCast panel starts hidden until toggled from toolbar.
      expect(find.byType(LyricsCanvasWidget), findsNothing);
      expect(find.byType(ActionChip), findsNothing);
      expect(find.byType(CastDockedPanel), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('preview_cast_action_btn')),
      );
      await tester.pumpAndSettle();

      final toggleBtn = find.byKey(
        const ValueKey<String>('cast_spectator_slide_toggle_btn'),
      );
      expect(
        find.descendant(
          of: find.byType(CastDockedPanel),
          matching: toggleBtn,
        ),
        findsOneWidget,
      );
      expect(find.text('Full lyrics'), findsOneWidget);

      // Show chords chip is checked by default in CastDockedPanel, and chords are visible.
      final showChordsChip = find.byKey(
        const ValueKey<String>('cast_spectator_show_chords_chip'),
      );
      expect(showChordsChip, findsOneWidget);
      expect(tester.widget<FilterChip>(showChordsChip).selected, isTrue);
      expect(find.textContaining('Dm Gm Bb A', findRichText: true), findsOneWidget);

      // Uncheck Show chords -> hides chords in Slide View while keeping lyrics.
      await tester.tap(showChordsChip);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(showChordsChip).selected, isFalse);
      expect(find.textContaining('Dm Gm Bb A', findRichText: true), findsNothing);
      expect(
        find.textContaining('Na szlak moich blizn', findRichText: true),
        findsOneWidget,
      );

      // Tap Full lyrics -> switches to full LyricsCanvasWidget in lyricsOnly style, and button flips to Slide view.
      await tester.tap(toggleBtn);
      await tester.pumpAndSettle();
      expect(find.byType(LyricsCanvasWidget), findsOneWidget);
      expect(
        tester.widget<LyricsCanvasWidget>(find.byType(LyricsCanvasWidget)).displayStyle,
        ChordsDisplayStyle.lyricsOnly,
      );
      expect(find.text('Slide view'), findsOneWidget);
      expect(find.byType(ActionChip), findsNothing);

      // Tap Slide view -> returns to Slide view and button flips back to Full lyrics.
      await tester.tap(toggleBtn);
      await tester.pumpAndSettle();
      expect(find.byType(LyricsCanvasWidget), findsNothing);
      expect(find.text('Full lyrics'), findsOneWidget);

      // Presenter switches to 1-line mode on an EMPTY line -> stays in Slide View
      // displaying empty slide (must NOT fall back to full LyricsCanvasWidget).
      scrollModeId = 2; // slides1
      visibleText = '';
      await tester.runAsync(() async {
        wsController.add(
          jsonEncode({
            'type': 'ScrollChangedEvent',
            'data': const <String, Object?>{},
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(find.byType(LyricsCanvasWidget), findsNothing);
      expect(find.text('Full lyrics'), findsOneWidget);
      expect(
        find.textContaining('Na szlak moich blizn', findRichText: true),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Presenter with empty Now Playing is offered to open & share the last opened song',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      await catalogStore.replaceFullCatalog(
        songs: [
          Song(
            id: 'uuid-last',
            title: 'Wish You Were Here',
            artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
            defaultVersionId: 'ver-1',
            versions: [
              SongVersion(
                id: 'ver-1',
                songId: 'uuid-last',
                versionNumber: 1,
                isDefault: true,
                language: 'en',
                content: '[Em]So, so you think you can [G]tell',
                metadata: const {'chords_notation': 3},
              ),
            ],
          ),
        ],
        artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
        syncState: const CatalogSyncState(catalogVersion: 1, lastRevision: 1),
      );
      await userStore.recordSongOpen(
        const SongRef(songId: 'uuid-last', isCustom: false),
        1700000000000,
      );

      Map<String, Object?>? sharedSong;
      var selectSongCalls = 0;

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast') {
          return (200, {
            'short_id': '919293',
            'public_member_id': 'owner-1',
            'member_name': 'Host',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/919293/song' && opts.method == 'POST') {
          selectSongCalls++;
          final body = opts.data as Map<String, Object?>;
          sharedSong = {
            'id': body['id'],
            'chosen_by': 'owner-1',
            'title': body['title'],
            'artist': body['artist'],
            'content': body['content'],
            'chords_notation_id': body['chords_notation_id'],
          };
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/919293') {
          return (200, {
            'short_id': '919293',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
            ],
            'song': sharedSong,
            'playlist': null,
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/919293/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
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

      // Start presenting with empty Now Playing -> offers last opened song.
      await tester.tap(find.text('Start presenting'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('cast_last_opened_song_tile')),
        findsOneWidget,
      );
      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(find.text('Pink Floyd'), findsOneWidget);

      final shareBtn = find.byKey(
        const ValueKey<String>('cast_share_last_song_btn'),
      );
      expect(shareBtn, findsOneWidget);

      await tester.tap(shareBtn);
      await tester.pumpAndSettle();

      expect(selectSongCalls, 1);
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '${AppRoutes.song}/cast/live',
      );
      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(find.byType(CastDockedPanel), findsNothing);
    },
  );

  test(
    'Mid-word chord (`dzieci mu[Gm7]szą spać`) preserves word intact when serialized and rendered without chords',
    () {
      final pipelineResult = const LyricsPipeline().process(
        content: 'dzieci mu[Gm7]szą spać',
        sourceNotation: ChordsNotation.english,
        targetNotation: ChordsNotation.english,
        displayStyle: ChordsDisplayStyle.chordsInline,
        screenWRelative: 80,
        measurer: const MonospaceTextMeasurer(),
      );
      expect(pipelineResult.arranged.lines, hasLength(1));

      final serialized = formatArrangedLineForCastSlide(
        pipelineResult.arranged.lines.single,
      );
      expect(serialized, 'dzieci mu[Gm7]szą spać');

      const normalStyle = TextStyle(color: Colors.white);
      const chordStyle = TextStyle(
        color: Colors.red,
        fontWeight: FontWeight.bold,
      );

      final withoutChords = buildSpectatorSlideSpans(
        slideText: serialized,
        notation: ChordsNotation.english,
        normalStyle: normalStyle,
        chordStyle: chordStyle,
        showChords: false,
      ).whereType<TextSpan>().map((s) => s.text ?? '').join();
      expect(withoutChords, 'dzieci muszą spać');
    },
  );

  testWidgets(
    'SongCast shows auto-dismissing snackbars for member join, leave, new song presented, and chat',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      final members = <Map<String, Object?>>[
        {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
        {'public_member_id': 'guest-me', 'name': 'Me', 'type': 'guest'},
      ];
      Map<String, Object?>? currentSong;
      final chatMessages = <Map<String, Object?>>[];

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/707070/join') {
          return (200, {
            'short_id': '707070',
            'public_member_id': 'guest-me',
            'member_name': 'Me',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/707070') {
          return (200, {
            'short_id': '707070',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': List<Map<String, Object?>>.from(members),
            'song': currentSong,
            'playlist': null,
            'scroll': null,
            'chat_messages': List<Map<String, Object?>>.from(chatMessages),
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/707070/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final castService = CastService(
        dio: dio,
        webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
      );
      final router = createAppRouter(initialLocation: AppRoutes.top);
      addTearDown(router.dispose);

      late WidgetRef capturedRef;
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
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SongbookApp();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(
        () => capturedRef
            .read(castControllerProvider.notifier)
            .joinRoom('707070', memberName: 'Me'),
      );
      await tester.pumpAndSettle();

      Future<void> triggerWs(String eventType) async {
        await tester.runAsync(() async {
          wsController.add(
            jsonEncode({'type': eventType, 'data': const <String, Object?>{}}),
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      // 1. Another member joins -> snackbar appears and auto-dismisses.
      members.add({
        'public_member_id': 'guest-2',
        'name': 'Happy Panda',
        'type': 'guest',
      });
      await triggerWs('CastMembersUpdatedEvent');
      expect(find.text('Happy Panda joined the room'), findsOneWidget);
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).persist, isFalse);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Happy Panda joined the room'), findsNothing);

      // 2. Member leaves -> snackbar appears and auto-dismisses.
      members.removeWhere((m) => m['public_member_id'] == 'guest-2');
      await triggerWs('CastMembersUpdatedEvent');
      expect(find.text('Happy Panda left the room'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Happy Panda left the room'), findsNothing);

      // 3. Presenter presents a new song -> snackbar with OPEN action, persist=false so it auto-dismisses!
      currentSong = {
        'id': 's-wonder',
        'chosen_by': 'owner-1',
        'title': 'Wonderwall',
        'artist': 'Oasis',
        'content': '[Em7]Today is gonna be the day',
        'chords_notation_id': 3,
      };
      await triggerWs('SongSelectedEvent');
      expect(find.text('Host presents: Wonderwall'), findsOneWidget);
      expect(find.text('OPEN'), findsOneWidget);
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).persist, isFalse);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Host presents: Wonderwall'), findsNothing);

      // 4. Chat message -> snackbar with OPEN action, persist=false so it auto-dismisses!
      chatMessages.add({
        'timestamp': 1700000099,
        'author': 'Host',
        'text': 'Ready to jam?',
      });
      await triggerWs('ChatMessageReceivedEvent');
      expect(find.text('Host: Ready to jam?'), findsOneWidget);
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).persist, isFalse);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Host: Ready to jam?'), findsNothing);
    },
  );

  testWidgets(
    'Presenter can clear playlist while keeping Now Playing song, and Spectator can sync back to live song from other songs and shell banner',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      await catalogStore.replaceFullCatalog(
        songs: [
          Song(
            id: 'uuid-other',
            title: 'Other Local Song',
            artists: const [Artist(id: 'art-1', name: 'Local Artist')],
            defaultVersionId: 'ver-other',
            versions: [
              SongVersion(
                id: 'ver-other',
                songId: 'uuid-other',
                versionNumber: 1,
                isDefault: true,
                language: 'en',
                content: '[C]Browsing on my own',
                metadata: const {'chords_notation': 3},
              ),
            ],
          ),
        ],
        artists: const [Artist(id: 'art-1', name: 'Local Artist')],
        syncState: const CatalogSyncState(catalogVersion: 1, lastRevision: 1),
      );

      var role = 'owner';
      var hasPlaylist = true;
      var clearPlaylistCalls = 0;

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast') {
          return (200, {
            'short_id': '818283',
            'public_member_id': 'me-1',
            'member_name': 'Player',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/818283/playlist' && opts.method == 'DELETE') {
          clearPlaylistCalls++;
          hasPlaylist = false;
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/818283') {
          return (200, {
            'short_id': '818283',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'me-1', 'name': 'Player', 'type': role},
            ],
            'song': {
              'id': 's-live',
              'chosen_by': 'host-1',
              'title': 'Campfire Live',
              'artist': 'Jam Band',
              'content': '[G]Singing around the fire',
              'chords_notation_id': 3,
            },
            'playlist': hasPlaylist
                ? {
                    'name': 'Evening Set',
                    'current_index': 0,
                    'songs': [
                      {
                        'id': 's-live',
                        'title': 'Campfire Live',
                        'artist': 'Jam Band',
                        'content': '[G]Singing around the fire',
                        'chords_notation_id': 3,
                      },
                      {
                        'id': 's-next',
                        'title': 'Encore Song',
                        'artist': 'Jam Band',
                        'content': '[C]Encore',
                        'chords_notation_id': 3,
                      },
                    ],
                  }
                : null,
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/818283/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final castService = CastService(
        dio: dio,
        webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
      );
      final router = createAppRouter(initialLocation: AppRoutes.cast);
      addTearDown(router.dispose);

      late WidgetRef capturedRef;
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
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SongbookApp();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Start presenting with active song + active playlist.
      await tester.tap(find.text('Start presenting'));
      await tester.pumpAndSettle();

      expect(find.text('Campfire Live'), findsOneWidget);
      expect(find.text('Playlist Queue · Evening Set'), findsOneWidget);
      final clearPlBtn = find.byKey(
        const ValueKey<String>('cast_clear_playlist_btn'),
      );
      expect(clearPlBtn, findsOneWidget);

      // Presenter clears playlist -> playlist cleared, Now Playing song remains intact!
      await tester.tap(clearPlBtn);
      await tester.pumpAndSettle();
      expect(clearPlaylistCalls, 1);
      expect(find.text('Campfire Live'), findsOneWidget);
      expect(find.text('Playlist Queue · Evening Set'), findsNothing);
      expect(clearPlBtn, findsNothing);

      // Switch to Spectator role and navigate to another song -> Sync-back chip appears!
      role = 'guest';
      await tester.runAsync(
        () => capturedRef.read(castControllerProvider.notifier).refreshSession(),
      );
      await tester.pumpAndSettle();

      unawaited(router.push('/song/public/uuid-other'));
      await tester.pumpAndSettle();
      expect(find.text('Other Local Song'), findsOneWidget);

      final syncChip = find.byKey(const ValueKey<String>('cast_sync_back_chip'));
      expect(syncChip, findsOneWidget);
      expect(find.text('Sync: Campfire Live'), findsOneWidget);

      // Tapping Sync chip jumps straight back to the shared live song.
      await tester.tap(syncChip);
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '${AppRoutes.song}/cast/live',
      );
      expect(find.text('Campfire Live'), findsOneWidget);

      // Navigating to Top shows Sync button on the AppShell live SongCast banner.
      router.go(AppRoutes.top);
      await tester.pumpAndSettle();
      final shellSyncBtn = find.byKey(
        const ValueKey<String>('shell_cast_sync_btn'),
      );
      expect(shellSyncBtn, findsOneWidget);

      await tester.tap(shellSyncBtn);
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '${AppRoutes.song}/cast/live',
      );
    },
  );

  test(
    'computeSpectatorSlideTransition moves forward slides up from below and backward slides down from above',
    () {
      // Forward (+1): incoming emerges from below (+40 -> 0) and fades in;
      // outgoing moves up (0 -> -40) and fades out.
      final fwdInStart = computeSpectatorSlideTransition(
        direction: 1,
        isIncoming: true,
        progress: 0.0,
        travelPx: 40.0,
      );
      expect(fwdInStart.dy, 40.0);
      expect(fwdInStart.opacity, 0.0);

      final fwdInEnd = computeSpectatorSlideTransition(
        direction: 1,
        isIncoming: true,
        progress: 1.0,
        travelPx: 40.0,
      );
      expect(fwdInEnd.dy, 0.0);
      expect(fwdInEnd.opacity, 1.0);

      final fwdOutMid = computeSpectatorSlideTransition(
        direction: 1,
        isIncoming: false,
        progress: 0.5,
        travelPx: 40.0,
      );
      expect(fwdOutMid.dy, -20.0);
      expect(fwdOutMid.opacity, 0.5);

      // Backward (-1): incoming emerges from above (-40 -> 0) and fades in;
      // outgoing moves down (0 -> +40) and fades out.
      final backInStart = computeSpectatorSlideTransition(
        direction: -1,
        isIncoming: true,
        progress: 0.0,
        travelPx: 40.0,
      );
      expect(backInStart.dy, -40.0);
      expect(backInStart.opacity, 0.0);

      final backOutMid = computeSpectatorSlideTransition(
        direction: -1,
        isIncoming: false,
        progress: 0.5,
        travelPx: 40.0,
      );
      expect(backOutMid.dy, 20.0);
      expect(backOutMid.opacity, 0.5);

      // Neutral (0): pure cross-fade with zero vertical offset.
      final neutral = computeSpectatorSlideTransition(
        direction: 0,
        isIncoming: true,
        progress: 0.25,
        travelPx: 40.0,
      );
      expect(neutral.dy, 0.0);
      expect(neutral.opacity, 0.25);
    },
  );

  testWidgets(
    'Spectator Slide View animates forward (emerge from below) and backward (emerge from above) on presenter scroll',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      var viewStart = 0.0;
      var visibleText = 'First line text';

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/515253/join') {
          return (200, {
            'short_id': '515253',
            'public_member_id': 'guest-1',
            'member_name': 'Spectator',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/515253') {
          return (200, {
            'short_id': '515253',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
              {
                'public_member_id': 'guest-1',
                'name': 'Spectator',
                'type': 'guest',
              },
            ],
            'song': {
              'id': 's-anim',
              'chosen_by': 'owner-1',
              'title': 'Animated Song',
              'artist': 'Band',
              'content': 'First line text\nSecond line text\nThird line text',
              'chords_notation_id': 3,
            },
            'playlist': null,
            'scroll': {
              'view_start': viewStart,
              'view_end': viewStart + 1.0,
              'visible_text': visibleText,
              'mode': 2, // slides1
            },
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/515253/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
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

      await tester.enterText(
        find.widgetWithText(TextField, 'Room code'),
        '515253',
      );
      await tester.tap(find.text('Join'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('First line text', findRichText: true), findsOneWidget);

      // Presenter advances forward to line 1 -> mid-animation, incoming Second line is BELOW outgoing First line.
      viewStart = 1.0;
      visibleText = 'Second line text';
      await tester.runAsync(() async {
        wsController.add(
          jsonEncode({
            'type': 'SongScrolledEvent',
            'data': const <String, Object?>{},
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      final firstCenterFwd = tester
          .getCenter(find.text('First line text', findRichText: true))
          .dy;
      final secondCenterFwd = tester
          .getCenter(find.text('Second line text', findRichText: true))
          .dy;
      expect(secondCenterFwd, greaterThan(firstCenterFwd));

      await tester.pumpAndSettle();
      expect(find.text('Second line text', findRichText: true), findsOneWidget);

      // Presenter moves backward to line 0 -> mid-animation, incoming First line is ABOVE outgoing Second line.
      viewStart = 0.0;
      visibleText = 'First line text';
      await tester.runAsync(() async {
        wsController.add(
          jsonEncode({
            'type': 'SongScrolledEvent',
            'data': const <String, Object?>{},
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      final firstCenterBack = tester
          .getCenter(find.text('First line text', findRichText: true))
          .dy;
      final secondCenterBack = tester
          .getCenter(find.text('Second line text', findRichText: true))
          .dy;
      expect(firstCenterBack, lessThan(secondCenterBack));

      await tester.pumpAndSettle();
      expect(find.text('First line text', findRichText: true), findsOneWidget);
    },
  );

  testWidgets(
    'SongCast Presenter opening a song with playlist context auto-attaches that playlist and selects the track',
    (tester) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      await catalogStore.upsertSongs([
        Song(
          id: 'song-1',
          title: 'First Campfire Song',
          artists: const [Artist(id: 'art-1', name: 'Folk Band')],
          defaultVersionId: 'v1',
          versions: [
            SongVersion(
              id: 'v1',
              songId: 'song-1',
              versionNumber: 1,
              isDefault: true,
              content: '[G]First campfire [C]verse',
            ),
          ],
        ),
        Song(
          id: 'song-2',
          title: 'Second Campfire Song',
          artists: const [Artist(id: 'art-1', name: 'Folk Band')],
          defaultVersionId: 'v2',
          versions: [
            SongVersion(
              id: 'v2',
              songId: 'song-2',
              versionNumber: 1,
              isDefault: true,
              content: '[Em]Second campfire [D]verse',
            ),
          ],
        ),
      ]);
      await userStore.upsertPlaylist(
        Playlist(
          id: 'pl-campfire',
          name: 'Campfire Set',
          songs: const [
            SongRef(songId: 'song-1', isCustom: false),
            SongRef(songId: 'song-2', isCustom: false),
          ],
        ),
      );

      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      final setPlaylistCalls = <Map<String, Object?>>[];
      final selectIndexCalls = <int>[];
      Map<String, Object?>? currentPlaylistJson;
      Map<String, Object?>? currentSongJson;

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast' && opts.method == 'POST') {
          return (200, {
            'short_id': '889900',
            'public_member_id': 'owner-1',
            'member_name': 'Host',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/889900/playlist' && opts.method == 'POST') {
          final body = Map<String, Object?>.from(opts.data as Map);
          setPlaylistCalls.add(body);
          currentPlaylistJson = {
            'name': body['name'],
            'playlist_short_id': 'cast-pl-1',
            'current_index': 0,
            'songs': body['songs'],
          };
          return (200, currentPlaylistJson!);
        }
        if (opts.path == '/cast/889900/playlist/select' &&
            opts.method == 'POST') {
          final body = Map<String, Object?>.from(opts.data as Map);
          final idx = (body['index'] as num).toInt();
          selectIndexCalls.add(idx);
          final songs = (currentPlaylistJson!['songs'] as List)
              .cast<Map<String, Object?>>();
          currentPlaylistJson = {
            ...currentPlaylistJson!,
            'current_index': idx,
          };
          currentSongJson = {
            ...songs[idx],
            'chosen_by': 'owner-1',
          };
          return (200, currentPlaylistJson!);
        }
        if (opts.path == '/cast/889900' && opts.method == 'GET') {
          return (200, {
            'short_id': '889900',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000020,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
            ],
            'song': currentSongJson,
            'playlist': currentPlaylistJson,
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/889900/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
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
            catalogStoreProvider.overrideWithValue(catalogStore),
            userDataStoreProvider.overrideWithValue(userStore),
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

      // Start presenting in a new SongCast room.
      await tester.tap(find.text('Start presenting'));
      await tester.pumpAndSettle();
      expect(find.textContaining('889900'), findsWidgets);

      // Presenter opens the 2nd song from "Campfire Set" playlist context.
      unawaited(router.push('/song/public/song-2?playlist=pl-campfire&index=1'));
      await tester.pumpAndSettle();

      expect(setPlaylistCalls, hasLength(1));
      expect(setPlaylistCalls.single['name'], 'Campfire Set');
      expect((setPlaylistCalls.single['songs'] as List).length, 2);
      expect(selectIndexCalls, [1]);

      // Stepping to the 1st song in the same playlist selects index 0 without re-uploading the playlist.
      unawaited(router.push('/song/public/song-1?playlist=pl-campfire&index=0'));
      await tester.pumpAndSettle();

      expect(setPlaylistCalls, hasLength(1));
      expect(selectIndexCalls, [1, 0]);
    },
  );

  testWidgets(
    'Cast queue sheet tap navigates to live preview without GoRouterState crash after pop',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);
      var currentIndex = 0;

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast') {
          return (200, {
            'short_id': '445566',
            'public_member_id': 'owner-1',
            'member_name': 'Host',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/445566/playlist/select') {
          final body = Map<String, Object?>.from(opts.data as Map);
          currentIndex = (body['index'] as num).toInt();
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/445566') {
          return (200, {
            'short_id': '445566',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000010 + currentIndex,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
            ],
            'song': {
              'id': currentIndex == 0 ? 's1' : 's2',
              'chosen_by': 'owner-1',
              'title': currentIndex == 0 ? 'First Tune' : 'Second Tune',
              'artist': 'Band',
              'content': '[G]Playing $currentIndex',
              'chords_notation_id': 3,
            },
            'playlist': {
              'name': 'Nav Queue',
              'current_index': currentIndex,
              'songs': [
                {
                  'id': 's1',
                  'title': 'First Tune',
                  'artist': 'Band',
                  'content': '[G]Playing 0',
                  'chords_notation_id': 3,
                },
                {
                  'id': 's2',
                  'title': 'Second Tune',
                  'artist': 'Band',
                  'content': '[C]Playing 1',
                  'chords_notation_id': 3,
                },
              ],
            },
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/445566/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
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

      await tester.tap(find.text('Start presenting'));
      await tester.pumpAndSettle();

      // Open the queue sheet from SongCast hub (/cast) and tap the 2nd song.
      final queueBtn = find.text('Manage');
      await tester.scrollUntilVisible(
        queueBtn,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(queueBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Second Tune'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(currentIndex, 1);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        '${AppRoutes.song}/cast/live',
      );
    },
  );

  test(
    'CastController drops stale in-flight create/join/rejoin sessions after leaveRoom',
    () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      final createGate = Completer<void>();
      final joinGate = Completer<void>();
      final rejoinSessionGate = Completer<void>();
      final droppedRooms = <String>[];

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast' && opts.method == 'POST') {
          await createGate.future;
          return (200, {
            'short_id': '111222',
            'public_member_id': 'owner-1',
            'member_name': 'Host',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/333444/join') {
          await joinGate.future;
          return (200, {
            'short_id': '333444',
            'public_member_id': 'guest-1',
            'member_name': 'Guest',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/rejoin') {
          return (200, {
            'short_id': '555666',
            'public_member_id': 'owner-1',
            'member_name': 'Host',
            'rejoined': true,
          });
        }
        if (opts.path == '/cast/555666' && opts.method == 'GET') {
          await rejoinSessionGate.future;
          return (200, {
            'short_id': '555666',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000001,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
            ],
            'song': null,
            'playlist': null,
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path.endsWith('/drop')) {
          final id = opts.path.split('/')[2];
          droppedRooms.add(id);
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final castService = CastService(
        dio: dio,
        webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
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

      final ctrl = container.read(castControllerProvider.notifier);

      // 1. Stale createRoom resolved after leaveRoom.
      final createFuture = ctrl.createRoom();
      await Future<void>.delayed(Duration.zero);
      await ctrl.leaveRoom();
      createGate.complete();
      expect(await createFuture, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(castControllerProvider).shortId, isNull);
      expect(droppedRooms, contains('111222'));

      // 2. Stale joinRoom resolved after leaveRoom.
      final joinFuture = ctrl.joinRoom('333444');
      await Future<void>.delayed(Duration.zero);
      await ctrl.leaveRoom();
      joinGate.complete();
      expect(await joinFuture, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(castControllerProvider).shortId, isNull);
      expect(droppedRooms, contains('333444'));

      // 3. Stale rejoinPreviousRoom interrupted during getSession by leaveRoom.
      final rejoinFuture = ctrl.rejoinPreviousRoom();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await ctrl.leaveRoom();
      rejoinSessionGate.complete();
      expect(await rejoinFuture, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(castControllerProvider).shortId, isNull);
      expect(droppedRooms, contains('555666'));
    },
  );

  test(
    'CastController guards post-await mutations and follow-up RPCs in refreshSession, presentSongItem, clearPresentedSong, and sendChat',
    () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      final refreshGate = Completer<void>();
      final setPlaylistGate = Completer<void>();
      final deselectGate = Completer<void>();
      final chatGate = Completer<void>();
      var blockRefresh = false;
      var getSessionCalls = 0;
      var selectPlaylistItemCalls = 0;
      var selectSongCalls = 0;

      Map<String, Object?> sessionJson() => {
        'short_id': '700800',
        'create_timestamp': 1700000000,
        'update_timestamp': 1700000001,
        'ttl': 3600,
        'members': [
          {'public_member_id': 'owner-1', 'name': 'Host', 'type': 'owner'},
        ],
        'song': null,
        'playlist': null,
        'scroll': null,
        'chat_messages': <Object?>[],
        'song_transposition': 0,
      };

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast' && opts.method == 'POST') {
          return (200, {
            'short_id': '700800',
            'public_member_id': 'owner-1',
            'member_name': 'Host',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/700800' && opts.method == 'GET') {
          getSessionCalls++;
          if (blockRefresh) await refreshGate.future;
          return (200, sessionJson());
        }
        if (opts.path == '/cast/700800/playlist' && opts.method == 'PUT') {
          await setPlaylistGate.future;
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/700800/playlist/select') {
          selectPlaylistItemCalls++;
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/700800/song' && opts.method == 'PUT') {
          selectSongCalls++;
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/700800/song' && opts.method == 'DELETE') {
          await deselectGate.future;
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/700800/chat' && opts.method == 'POST') {
          await chatGate.future;
          return (200, const <String, Object?>{});
        }
        if (opts.path == '/cast/700800/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final castService = CastService(
        dio: dio,
        webSocketConnector: (_) => _FakeWebSocketChannel(wsController),
      );
      final catalogStore = DriftCatalogStore(db);
      final testSong = Song(
        id: 'pub-1',
        title: 'Race Tune',
        artists: const [Artist(id: 'a1', name: 'Band')],
        versions: [
          SongVersion(
            id: 'v1',
            songId: 'pub-1',
            versionNumber: 1,
            isDefault: true,
            content: '[G]Hi',
          ),
        ],
      );
      await catalogStore.upsertSongs([testSong]);

      final container = ProviderContainer(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          catalogStoreProvider.overrideWithValue(catalogStore),
          secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
          catalogSeedLoaderProvider.overrideWithValue(
            _NoopSeedLoader(catalogStore),
          ),
          castServiceProvider.overrideWithValue(castService),
        ],
      );
      addTearDown(container.dispose);

      // Load song into libraryControllerProvider.
      await container.read(libraryControllerProvider.notifier).reloadFromStore();
      final ctrl = container.read(castControllerProvider.notifier);
      expect(await ctrl.createRoom(), isTrue);

      // 1. Stale refreshSession with queued retry does not overwrite or retry after leaveRoom.
      blockRefresh = true;
      getSessionCalls = 0;
      final refresh1 = ctrl.refreshSession();
      final refresh2 = ctrl.refreshSession();
      await Future<void>.delayed(Duration.zero);
      await ctrl.leaveRoom();
      refreshGate.complete();
      await Future.wait([refresh1, refresh2]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(getSessionCalls, 1);
      expect(container.read(castControllerProvider).shortId, isNull);
      expect(container.read(castControllerProvider).session, isNull);

      // Re-join for remaining race checks.
      blockRefresh = false;
      expect(await ctrl.createRoom(), isTrue);
      getSessionCalls = 0;

      // 2. presentSongItem stops before selectPlaylistItem / selectSong / refreshSession after leaveRoom.
      final presentFuture = ctrl.presentSongItem(
        SongListItem.fromPublic(testSong),
        playlist: Playlist(
          id: 'pl-1',
          name: 'Set',
          songs: const [SongRef(songId: 'pub-1', isCustom: false)],
        ),
        playlistIndex: 0,
      );
      await Future<void>.delayed(Duration.zero);
      await ctrl.leaveRoom();
      setPlaylistGate.complete();
      await presentFuture;
      expect(selectPlaylistItemCalls, 0);
      expect(selectSongCalls, 0);
      expect(getSessionCalls, 0);

      // Re-join for clearPresentedSong & sendChat.
      expect(await ctrl.createRoom(), isTrue);
      getSessionCalls = 0;
      final clearFuture = ctrl.clearPresentedSong();
      await Future<void>.delayed(Duration.zero);
      await ctrl.leaveRoom();
      deselectGate.complete();
      await clearFuture;
      expect(getSessionCalls, 0);

      expect(await ctrl.createRoom(), isTrue);
      getSessionCalls = 0;
      final chatFuture = ctrl.sendChat('hello');
      await Future<void>.delayed(Duration.zero);
      await ctrl.leaveRoom();
      chatGate.complete();
      await chatFuture;
      expect(getSessionCalls, 0);
    },
  );

  test(
    'CastController ignores duplicate reconnect callbacks from a cleared or replaced socket',
    () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final readyCompleter = Completer<void>();
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/909090/join') {
          return (200, {
            'short_id': '909090',
            'public_member_id': 'guest-1',
            'member_name': 'Guest',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/909090') {
          return (200, {
            'short_id': '909090',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000001,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'guest-1', 'name': 'Guest', 'type': 'guest'},
            ],
            'song': null,
            'playlist': null,
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final castService = CastService(
        dio: dio,
        webSocketConnector: (_) => _ControllableReadyWsChannel(
          wsController,
          readyCompleter.future,
        ),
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

      final ctrl = container.read(castControllerProvider.notifier);
      expect(await ctrl.joinRoom('909090'), isTrue);

      // First failure triggers reconnect and clears _channel to null.
      wsController.addError(Exception('socket error'));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(castControllerProvider).reconnectAttempts, 1);

      // Late ready error and stream done from the SAME cleared channel must NOT double-increment.
      readyCompleter.completeError(Exception('ready failed'));
      await wsController.close();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(container.read(castControllerProvider).reconnectAttempts, 1);
    },
  );

  test(
    'CastController reconnects quietly on resume, restarts stale WS, alerts only after 3 consecutive silent failures, and keeps 404/explicit errors immediate',
    () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final wsController = StreamController<Object?>.broadcast();
      addTearDown(wsController.close);
      var wsOpens = 0;
      var getSessionStatus = 200;
      var now = DateTime.utc(2026, 12, 24, 12, 0, 0);

      final dio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      dio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path == '/cast/334455/join') {
          return (200, {
            'short_id': '334455',
            'public_member_id': 'm-1',
            'member_name': 'Tester',
            'rejoined': false,
          });
        }
        if (opts.path == '/cast/334455') {
          if (getSessionStatus != 200) {
            return (getSessionStatus, {'error': 'Temporary outage'});
          }
          return (200, {
            'short_id': '334455',
            'create_timestamp': 1700000000,
            'update_timestamp': 1700000010,
            'ttl': 3600,
            'members': [
              {'public_member_id': 'm-1', 'name': 'Tester', 'type': 'member'},
            ],
            'song': null,
            'playlist': null,
            'scroll': null,
            'chat_messages': <Object?>[],
            'song_transposition': 0,
          });
        }
        if (opts.path == '/cast/334455/drop') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final castService = CastService(
        dio: dio,
        webSocketConnector: (_) {
          wsOpens++;
          return _FakeWebSocketChannel(wsController);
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

      final ctrl = container.read(castControllerProvider.notifier);
      ctrl.clock = () => now;
      expect(await ctrl.joinRoom('334455'), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(wsOpens, 1);
      expect(
        container.read(castControllerProvider).status,
        CastConnectionStatus.connected,
      );

      // Short background (<10s) with recent WS activity keeps socket open.
      ctrl.handleAppBackgrounded();
      now = now.add(const Duration(seconds: 3));
      ctrl.handleAppResumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(wsOpens, 1);

      // Long background (>=10s) restarts stale socket quietly on resume.
      ctrl.handleAppBackgrounded();
      now = now.add(const Duration(seconds: 15));
      getSessionStatus = 503;
      ctrl.handleAppResumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(wsOpens, 2);

      // Failure #1 (from resume above): suppressed, status flips to reconnecting.
      expect(
        container.read(castControllerProvider).latestErrorEvent,
        isNull,
      );
      expect(container.read(castControllerProvider).error, isNull);
      expect(
        container.read(castControllerProvider).status,
        CastConnectionStatus.reconnecting,
      );

      // Failure #2 (silent): still suppressed.
      await ctrl.refreshSession(silentOnTransientError: true);
      expect(
        container.read(castControllerProvider).latestErrorEvent,
        isNull,
      );
      expect(
        container.read(castControllerProvider).status,
        CastConnectionStatus.reconnecting,
      );

      // Failure #3 (silent): emits error event once.
      await ctrl.refreshSession(silentOnTransientError: true);
      final err3 = container.read(castControllerProvider).latestErrorEvent;
      expect(err3, isNotNull);
      expect(
        container.read(castControllerProvider).error,
        contains('Temporary outage'),
      );

      // Failure #4 (silent): does NOT spam a duplicate error event.
      await ctrl.refreshSession(silentOnTransientError: true);
      expect(
        container.read(castControllerProvider).latestErrorEvent?.id,
        err3!.id,
      );

      // Recovery resets consecutive failure counter & error text.
      getSessionStatus = 200;
      await ctrl.refreshSession(silentOnTransientError: true);
      expect(container.read(castControllerProvider).error, isNull);

      // After recovery, a fresh silent failure is suppressed again.
      getSessionStatus = 503;
      await ctrl.refreshSession(silentOnTransientError: true);
      expect(
        container.read(castControllerProvider).latestErrorEvent?.id,
        err3.id,
      );

      // Explicit manual refresh still reports errors immediately.
      await ctrl.refreshSession();
      final explicitErr =
          container.read(castControllerProvider).latestErrorEvent;
      expect(explicitErr!.id, greaterThan(err3.id));

      // 404 room ended/expired still disconnects & reports immediately even when silent.
      getSessionStatus = 404;
      await ctrl.refreshSession(silentOnTransientError: true);
      expect(container.read(castControllerProvider).isInRoom, isFalse);
      expect(
        container.read(castControllerProvider).latestErrorEvent!.id,
        greaterThan(explicitErr.id),
      );
    },
  );

  testWidgets(
    'LyricsCanvasController.animateScrollToY scrolls smoothly without firing manual scroll callbacks and cancels on drag',
    (tester) async {
      tester.view.physicalSize = const Size(400, 320);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ctrl = LyricsCanvasController();
      addTearDown(ctrl.dispose);
      final manualDeltas = <double>[];
      final lyrics = List.generate(40, (i) => 'Line $i sample lyrics').join('\n');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LyricsCanvasWidget(
              controller: ctrl,
              rawContent: lyrics,
              sourceNotation: ChordsNotation.english,
              targetNotation: ChordsNotation.english,
              displayStyle: ChordsDisplayStyle.chordsInline,
              fontFamily: FontFamilyPreference.sans,
              fontSize: 20,
              transposition: 0,
              forceSharps: false,
              horizontalScroll: false,
              showEyeFocus: false,
              onManualScrollLines: manualDeltas.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final targetY = ctrl.lineHeightPx * 8;
      expect(targetY, greaterThan(0));
      expect(ctrl.scrollY, 0.0);

      // Animate to targetY -> starts smoothly, does not jump immediately.
      ctrl.animateScrollToY(targetY);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final midY = ctrl.scrollY;
      expect(midY, greaterThan(0.0));
      expect(midY, lessThan(targetY));
      expect(manualDeltas, isEmpty);

      // Retarget mid-flight to a further line -> glides smoothly without resetting to 0.
      final secondTargetY = ctrl.lineHeightPx * 12;
      ctrl.animateScrollToY(secondTargetY);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final midY2 = ctrl.scrollY;
      expect(midY2, greaterThan(midY));
      expect(midY2, lessThan(secondTargetY));
      expect(manualDeltas, isEmpty);

      await tester.pumpAndSettle();
      expect(ctrl.scrollY, closeTo(secondTargetY, 0.5));
      expect(manualDeltas, isEmpty);

      // Pointer down / drag cancels an active follow animation immediately.
      ctrl.animateScrollToY(0.0, duration: const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final beforeStop = ctrl.scrollY;
      expect(beforeStop, lessThan(secondTargetY));
      final gesture = await tester.startGesture(const Offset(200, 160));
      await tester.pump(const Duration(milliseconds: 250));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(ctrl.scrollY, closeTo(beforeStop, 0.5));
    },
  );

  test(
    'CastScroll preserves scroll_fraction in JSON and omits it when null',
    () {
      const withFraction = CastScroll(
        viewStart: 12.0,
        viewEnd: 24.0,
        scrollFraction: 0.53,
      );
      expect(withFraction.toJson()['scroll_fraction'], 0.53);
      final parsed = CastScroll.fromJson(withFraction.toJson());
      expect(parsed.scrollFraction, 0.53);
      expect(parsed.viewStart, 12.0);

      final clamped = CastScroll.fromJson(const {
        'view_start': 5.0,
        'view_end': 10.0,
        'scroll_fraction': 1.4,
      });
      expect(clamped.scrollFraction, 1.0);

      final legacy = CastScroll.fromJson(const {
        'view_start': 5.0,
        'view_end': 10.0,
      });
      expect(legacy.scrollFraction, isNull);
      expect(legacy.toJson().containsKey('scroll_fraction'), isFalse);
    },
  );

  test(
    'CastService.normalizeRoomCode strips non-numeric characters while keeping URL extraction',
    () {
      expect(CastService.normalizeRoomCode('#043817'), '043817');
      expect(CastService.normalizeRoomCode(' 043 817 '), '043817');
      expect(CastService.normalizeRoomCode('#043-817'), '043817');
      expect(CastService.normalizeRoomCode('###'), '');
      expect(
        CastService.normalizeRoomCode('https://songbook.igrek.dev/c/043817'),
        '043817',
      );
      expect(
        CastService.normalizeRoomCode(
          'https://songbook.igrek.dev/app/#/cast/043817',
        ),
        '043817',
      );
    },
  );

  testWidgets(
    'SongCast percentage scroll syncs 0%, 53%, and 100% linearly between small-font phone presenter and large-font desktop spectator',
    (tester) async {
      final lyrics = List.generate(
        45,
        (i) => '[G]Line $i sample [C]lyrics for [D]scroll sync test',
      ).join('\n');

      // 1. Capture presenter scroll_fraction at 0%, 53%, and 100% on a phone (390x844, 14pt).
      final capturedScrolls = <CastScroll>[];
      final phoneDb = SongbookDatabase(NativeDatabase.memory());
      addTearDown(phoneDb.close);
      final phoneCatalog = DriftCatalogStore(phoneDb);
      final phoneUser = DriftUserDataStore(phoneDb);
      await phoneUser.saveSettings(AppSettings(fontSize: 14.0));
      final songItem = SongListItem.fromCustom(
        CustomSong(
          id: 'song-sync-pct',
          title: 'Scroll Test Song',
          artist: 'Tester',
          content: lyrics,
        ),
      );
      await phoneUser.upsertCustomSong(songItem.customSong!);

      final phoneWs = StreamController<Object?>.broadcast();
      addTearDown(phoneWs.close);
      final phoneDio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      var serverScroll = <String, Object?>{
        'view_start': 0.0,
        'view_end': 10.0,
        'visible_text': null,
        'mode': CastScrollControl.shareScroll.id,
        'scroll_fraction': 0.0,
      };
      Map<String, Object?> makeSessionJson() => {
        'short_id': '809102',
        'create_timestamp': 1700000000,
        'update_timestamp': 1700000000,
        'ttl': 3600,
        'members': [
          {
            'public_member_id': 'owner-1',
            'name': 'Phone Host',
            'type': 'owner',
          },
          {
            'public_member_id': 'guest-1',
            'name': 'Desktop Viewer',
            'type': 'guest',
          },
        ],
        'song': {
          'id': 'song-sync-pct',
          'chosen_by': 'owner-1',
          'title': 'Scroll Test Song',
          'artist': 'Tester',
          'content': lyrics,
          'chords_notation_id': ChordsNotation.english.id,
          'metadata': const <String, Object?>{},
        },
        'scroll': serverScroll,
        'chat_messages': const <Object?>[],
      };

      phoneDio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path.endsWith('/cast') && opts.method == 'POST') {
          return (
            200,
            {
              'short_id': '809102',
              'public_member_id': 'owner-1',
              'member_name': 'Phone Host',
            },
          );
        }
        if (opts.path.endsWith('/cast/809102/scroll') &&
            opts.method == 'POST') {
          final body = (opts.data! as Map).map(
            (k, v) => MapEntry(k.toString(), v),
          );
          capturedScrolls.add(CastScroll.fromJson(body));
          serverScroll = body;
          return (200, const <String, Object?>{});
        }
        if (opts.path.endsWith('/cast/809102') && opts.method == 'GET') {
          return (200, makeSessionJson());
        }
        return (200, const <String, Object?>{});
      });

      final phoneRouter = createAppRouter(
        initialLocation: '/song/custom/song-sync-pct',
      );
      addTearDown(phoneRouter.dispose);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(phoneDb),
            catalogStoreProvider.overrideWithValue(phoneCatalog),
            userDataStoreProvider.overrideWithValue(phoneUser),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(phoneCatalog),
            ),
            castServiceProvider.overrideWithValue(
              CastService(
                dio: phoneDio,
                webSocketConnector: (_) => _FakeWebSocketChannel(phoneWs),
              ),
            ),
            appRouterProvider.overrideWithValue(phoneRouter),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      final phoneCtx = tester.element(find.byType(LyricsCanvasWidget));
      final phoneContainer = ProviderScope.containerOf(phoneCtx);
      await tester.runAsync(
        () => phoneContainer
            .read(castControllerProvider.notifier)
            .createRoom(memberName: 'Phone Host'),
      );
      await tester.pumpAndSettle();

      final phoneCanvas = tester.widget<LyricsCanvasWidget>(
        find.byType(LyricsCanvasWidget),
      );
      final phoneMaxY = phoneCanvas.controller.maxScrollY;
      expect(phoneMaxY, greaterThan(0));

      Future<CastScroll> drivePresenterToFraction(double fraction) async {
        final beforeCount = capturedScrolls.length;
        final target = fraction * phoneMaxY;
        phoneCanvas.controller.scrollByPixels(
          dy: target - phoneCanvas.controller.scrollY,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(capturedScrolls.length, greaterThan(beforeCount));
        return capturedScrolls.last;
      }

      // Move 53% -> 100% -> 0% so every position triggers a scroll event.
      final sent53 = await drivePresenterToFraction(0.53);
      final sent100 = await drivePresenterToFraction(1.0);
      final sent0 = await drivePresenterToFraction(0.0);
      expect(sent0.scrollFraction, closeTo(0.0, 0.001));
      expect(sent53.scrollFraction, closeTo(0.53, 0.005));
      expect(sent100.scrollFraction, closeTo(1.0, 0.001));

      // Flush unawaited rating-milestone updates on the phone container before replacing it.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      // 2. Now render spectator on a desktop viewport (1280x720) with MUCH larger font (64pt).
      final deskDb = SongbookDatabase(NativeDatabase.memory());
      addTearDown(deskDb.close);
      final deskCatalog = DriftCatalogStore(deskDb);
      final deskUser = DriftUserDataStore(deskDb);
      await deskUser.saveSettings(AppSettings(fontSize: 64.0));
      final deskWs = StreamController<Object?>.broadcast();
      addTearDown(deskWs.close);
      final deskDio = Dio(
        BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
      );
      deskDio.httpClientAdapter = _MockCastAdapter((opts) async {
        if (opts.path.endsWith('/cast/809102/join') && opts.method == 'POST') {
          return (
            200,
            {
              'short_id': '809102',
              'public_member_id': 'guest-1',
              'member_name': 'Desktop Viewer',
            },
          );
        }
        if (opts.path.endsWith('/cast/809102') && opts.method == 'GET') {
          return (200, makeSessionJson());
        }
        return (200, const <String, Object?>{});
      });

      final deskRouter = createAppRouter(initialLocation: AppRoutes.cast);
      addTearDown(deskRouter.dispose);
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;

      serverScroll = sent0.toJson();
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            songbookDatabaseProvider.overrideWithValue(deskDb),
            catalogStoreProvider.overrideWithValue(deskCatalog),
            userDataStoreProvider.overrideWithValue(deskUser),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(deskCatalog),
            ),
            castServiceProvider.overrideWithValue(
              CastService(
                dio: deskDio,
                webSocketConnector: (_) => _FakeWebSocketChannel(deskWs),
              ),
            ),
            appRouterProvider.overrideWithValue(deskRouter),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      final deskCtx = tester.element(find.byType(SongbookApp));
      final deskContainer = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );
      expect(deskCtx, isNotNull);
      await tester.runAsync(
        () => deskContainer
            .read(castControllerProvider.notifier)
            .joinRoom('809102', memberName: 'Desktop Viewer'),
      );
      await tester.pumpAndSettle();
      deskRouter.go('/song/cast/live');
      await tester.pumpAndSettle();

      final deskCanvas = tester.widget<LyricsCanvasWidget>(
        find.byType(LyricsCanvasWidget),
      );
      final deskMaxY = deskCanvas.controller.maxScrollY;
      // Sanity check: desktop 64pt has vastly more scroll range than phone 14pt!
      expect(deskMaxY, greaterThan(phoneMaxY * 3));

      Future<void> pushRemoteScroll(CastScroll scroll) async {
        serverScroll = scroll.toJson();
        await tester.runAsync(
          () => deskContainer
              .read(castControllerProvider.notifier)
              .refreshSession(),
        );
        await tester.pump();
        await tester.pumpAndSettle();
      }

      // 0% on phone -> exact 0.0 on desktop.
      await pushRemoteScroll(sent0);
      expect(deskCanvas.controller.scrollY, closeTo(0.0, 0.5));

      // 53% on phone -> exact 53% of desktop maxScrollY (NOT viewStart * deskLineHeightPx).
      await pushRemoteScroll(sent53);
      expect(deskCanvas.controller.scrollY, closeTo(0.53 * deskMaxY, 2.0));

      // Near-end 99.94% followed by exact 100% -> STILL reaches exact deskMaxY.
      await pushRemoteScroll(
        const CastScroll(viewStart: 20, viewEnd: 30, scrollFraction: 0.9994),
      );
      await pushRemoteScroll(sent100);
      expect(deskCanvas.controller.scrollY, closeTo(deskMaxY, 0.5));
      expect(deskCanvas.controller.canScrollDown, isFalse);

      // Near-top 0.06% followed by exact 0% -> STILL reaches exact 0.0.
      await pushRemoteScroll(
        const CastScroll(viewStart: 0.1, viewEnd: 10, scrollFraction: 0.0006),
      );
      await pushRemoteScroll(sent0);
      expect(deskCanvas.controller.scrollY, closeTo(0.0, 0.5));
    },
  );
}

class _ControllableReadyWsChannel implements WebSocketChannel {
  _ControllableReadyWsChannel(this.incoming, this.readyFuture);

  final StreamController<Object?> incoming;
  final Future<void> readyFuture;
  // ignore: close_sinks
  final _FakeWebSocketSink _sink = _FakeWebSocketSink();

  @override
  int? get closeCode => _sink.closed ? 1000 : null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => readyFuture;

  @override
  WebSocketSink get sink => _sink;

  @override
  Stream<Object?> get stream => incoming.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
