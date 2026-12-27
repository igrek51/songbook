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
import 'package:songbook/core/logging/app_log_buffer.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/admin/admin_service.dart';
import 'package:songbook/features/catalog/library_controller.dart';
import 'package:songbook/features/secret/secret_commander.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';

class _FakeReviewBridge extends NoopPlatformBridge {
  _FakeReviewBridge({required this.supported, required this.launchResult});

  bool supported;
  bool launchResult;
  int requestCalls = 0;

  @override
  Future<bool> isInAppReviewSupported() async => supported;

  @override
  Future<bool> requestInAppReview() async {
    requestCalls++;
    return launchResult;
  }
}

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _MockAdminAdapter implements HttpClientAdapter {
  _MockAdminAdapter(this.handler);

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
      status == 204 ? '' : jsonEncode(body),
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
  group('AdminService (/api/v2/admin/*)', () {
    test('calls verified admin endpoints including /admin/feedback/{id}/messages', () async {
      final paths = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockAdminAdapter((opts) async {
        paths.add('${opts.method} ${opts.path}');
        if (opts.path == '/admin/me') {
          return (200, {
            'id': 'tok-1',
            'name': 'flutter-admin',
            'scopes': ['proposals:review', 'feedback:reply', 'songs:write'],
            'created_at': '2026-12-01T00:00:00Z',
          });
        }
        if (opts.path == '/admin/proposals') {
          return (200, {
            'proposals': [
              {
                'id': 'pr-1',
                'title': 'Blackbird',
                'artist': 'The Beatles',
                'content': '[G]Blackbird singing',
                'status': 'proposed',
                'source': 'app',
                'submitted_at': '2026-12-10T10:00:00Z',
                'updated_at': '2026-12-10T10:00:00Z',
              },
            ],
            'has_more': false,
          });
        }
        if (opts.path == '/admin/proposals/pr-1/approve') {
          return (200, {'status': 'approved'});
        }
        if (opts.path == '/admin/feedback/th-9/messages') {
          return (201, {
            'id': 'msg-2',
            'author_type': 'admin',
            'author_name': 'igrek',
            'body': 'Fixed in catalog!',
          });
        }
        if (opts.path == '/admin/feedback/th-9/close') {
          return (200, {'status': 'closed'});
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final service = AdminService(dio);
      final me = await service.verifyToken(explicitToken: 'secret-token');
      expect(me.name, 'flutter-admin');
      expect(me.hasScope('proposals:review'), isTrue);

      final proposals = await service.listProposals();
      expect(proposals.single.title, 'Blackbird');

      await service.approveProposal('pr-1', title: 'Blackbird');
      final reply = await service.replyFeedbackThread('th-9', 'Fixed in catalog!');
      expect(reply.isFromAdmin, isTrue);
      await service.closeFeedbackThread('th-9');

      expect(paths, contains('POST /admin/feedback/th-9/messages'));
      expect(paths, contains('POST /admin/feedback/th-9/close'));

      final summary = AdminFeedbackThreadSummary.fromJson({
        'id': 'th-9',
        'account_id': 'acc-1',
        'subject': 'Audio glitch',
        'category': 'bug',
        'status': 'open',
        'metadata': {'app_version': '2.0.0', 'platform': 'web Android'},
      });
      expect(summary.category, 'bug');
      expect(summary.appVersion, '2.0.0');
      expect(summary.platform, 'web Android');

      final detail = AdminFeedbackThread.fromJson({
        'id': 'th-9',
        'account_id': 'acc-1',
        'subject': 'Audio glitch',
        'category': 'bug',
        'status': 'open',
        'metadata': {'app_version': '2.0.0', 'platform': 'Android'},
        'messages': const <Object?>[],
      });
      expect(detail.appVersion, '2.0.0');
      expect(detail.platform, 'Android');
    });

    test(
      'AdminAuthNotifier ignores stale restoreSession and signIn results after newer auth action',
      () async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final kv = InMemorySecureKvStore();
        final identity = DeviceIdentityService(kv);
        await identity.setAdminToken('old-token');

        final restoreGate = Completer<void>();
        final slowGoodGate = Completer<void>();
        final slowBadGate = Completer<void>();

        final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
        dio.httpClientAdapter = _MockAdminAdapter((opts) async {
          if (opts.path == '/admin/me') {
            final tok = opts.headers['X-Auth-Token']?.toString();
            if (tok == 'old-token') {
              await restoreGate.future;
              return (401, {'detail': 'Unauthorized'});
            }
            if (tok == 'good-token') {
              return (200, {
                'id': 'tok-good',
                'name': 'good',
                'scopes': ['songs:write'],
                'created_at': '2026-12-01T00:00:00Z',
              });
            }
            if (tok == 'slow-good-token') {
              await slowGoodGate.future;
              return (200, {
                'id': 'tok-slow-good',
                'name': 'slow-good',
                'scopes': ['songs:write'],
                'created_at': '2026-12-01T00:00:00Z',
              });
            }
            if (tok == 'slow-bad-token') {
              await slowBadGate.future;
              return (401, {'detail': 'Invalid token'});
            }
          }
          return (200, const <String, Object?>{});
        });

        final container = ProviderContainer(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            secureKvStoreProvider.overrideWithValue(kv),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(DriftCatalogStore(db)),
            ),
            songbookDioProvider.overrideWithValue(dio),
          ],
        );
        addTearDown(container.dispose);

        final auth = container.read(adminAuthProvider.notifier);
        // Trigger stale restoreSession explicitly.
        final restoreFuture = auth.restoreSession();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Newer signIn succeeds while old restoreSession is still in flight.
        final info = await auth.signIn('good-token');
        expect(info.name, 'good');
        expect(container.read(adminAuthProvider).isSignedIn, isTrue);

        // Stale 401 arrives -> must NOT clear token or sign out!
        restoreGate.complete();
        await restoreFuture;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(await identity.getAdminToken(), 'good-token');
        expect(container.read(adminAuthProvider).isSignedIn, isTrue);
        expect(container.read(adminAuthProvider).tokenInfo?.name, 'good');

        // Stale slow signIn succeeds AFTER signOut -> must NOT persist or restore session.
        final slowGoodFuture = auth.signIn('slow-good-token');
        await Future<void>.delayed(Duration.zero);
        await auth.signOut();
        slowGoodGate.complete();
        await slowGoodFuture;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(await identity.getAdminToken(), isNull);
        expect(container.read(adminAuthProvider).isSignedIn, isFalse);

        // Stale slow failing signIn rejects AFTER signOut -> must NOT set error on signed-out state.
        final slowBadFuture = auth.signIn('slow-bad-token');
        final caught = expectLater(slowBadFuture, throwsA(anything));
        await Future<void>.delayed(Duration.zero);
        await auth.signOut();
        slowBadGate.complete();
        await caught;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(adminAuthProvider).isSignedIn, isFalse);
        expect(container.read(adminAuthProvider).error, isNull);
      },
    );
  });

  group('SecretCommander & Admin Drawer Gate', () {
    testWidgets('hides Admin in drawer until signed in and rejects unsafe legacy commands', (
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

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockAdminAdapter((opts) async {
        if (opts.path == '/admin/me') {
          final tok = opts.headers['X-Auth-Token']?.toString();
          if (tok == 'valid-admin-token') {
            return (200, {
              'id': 'tok-1',
              'name': 'flutter-admin',
              'scopes': ['proposals:review', 'feedback:reply'],
              'created_at': '2026-12-01T00:00:00Z',
            });
          }
          return (401, {'detail': 'Invalid token'});
        }
        if (opts.path == '/admin/proposals') {
          return (200, {'proposals': <Object?>[], 'has_more': false});
        }
        if (opts.path == '/admin/feedback/threads') {
          return (200, {'threads': <Object?>[], 'has_more': false});
        }
        return (200, const <String, Object?>{});
      });

      final router = createAppRouter(initialLocation: AppRoutes.top);
      addTearDown(router.dispose);

      WidgetRef? capturedRef;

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
            songbookDioProvider.overrideWithValue(dio),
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

      // Open drawer while signed out -> Admin entry must be hidden.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      final drawerScroll = find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Settings'),
        200,
        scrollable: drawerScroll,
      );
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Admin'), findsNothing);

      // Run secret commands through SecretCommander.
      final commander = SecretCommander();
      final blocked = (await tester.runAsync(
        () => commander.execute(capturedRef!, 'shell ls'),
      ))!;
      expect(blocked.isError, isTrue);
      expect(blocked.message, contains('removed in Songbook v2'));

      for (final cowCmd in const ['mo', 'moo', 'MOOOO', 'mu', 'muu', 'MUUUU']) {
        final cow = (await tester.runAsync(
          () => commander.execute(capturedRef!, cowCmd),
        ))!;
        expect(cow.isError, isFalse, reason: 'Expected $cowCmd to trigger cow');
        expect(cow.message, contains('Congratulations!'));
        expect(cow.message, contains('You have found a'));
        expect(cow.message, contains('secret Cow Level.'));
        expect(cow.message, contains('^__^'));
      }
      final nonCow = (await tester.runAsync(
        () => commander.execute(capturedRef!, 'more'),
      ))!;
      expect(nonCow.isError, isTrue);
      expect(nonCow.message, 'Unknown command "more".');
      expect(nonCow.message.toLowerCase(), isNot(contains('help')));

      final emptyRes = (await tester.runAsync(
        () => commander.execute(capturedRef!, '   '),
      ))!;
      expect(emptyRes.isError, isTrue);
      expect(emptyRes.message.toLowerCase(), isNot(contains('help')));

      // Drawer ends with the barely-visible "???" entry that opens Secret dialog.
      await tester.scrollUntilVisible(
        find.text('???'),
        200,
        scrollable: drawerScroll,
      );
      await tester.ensureVisible(find.text('???'));
      await tester.pumpAndSettle();
      final secretTileText = tester.widget<Text>(find.text('???'));
      expect(secretTileText.style?.color?.a, lessThan(0.25));
      await tester.tap(find.text('???'));
      await tester.pumpAndSettle();
      expect(find.text('Type a command'), findsOneWidget);
      expect(find.textContaining('Type "help"'), findsNothing);
      final cmdField = tester.widget<TextField>(find.byType(TextField));
      expect(cmdField.decoration?.hintText, isNull);

      // Running `help` omits hidden admin commands (login/logout/admin).
      await tester.enterText(find.byType(TextField), 'help');
      await tester.tap(find.widgetWithText(FilledButton, 'Run'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Available commands:'), findsOneWidget);
      expect(find.textContaining('login <token>'), findsNothing);
      expect(find.textContaining('- logout :'), findsNothing);
      expect(find.textContaining('- admin :'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Muuu');
      await tester.tap(find.widgetWithText(FilledButton, 'Run'));
      await tester.pumpAndSettle();
      expect(find.textContaining('secret Cow Level.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await tester.pumpAndSettle();

      // Re-open drawer before verifying Admin reveal after login.
      await tester.tap(find.byIcon(Icons.menu).first);
      await tester.pumpAndSettle();

      final login = (await tester.runAsync(
        () => commander.execute(capturedRef!, 'login valid-admin-token'),
      ))!;
      expect(login.isError, isFalse);
      expect(login.openAdminPanel, isTrue);
      await tester.pumpAndSettle();

      // Drawer now reveals Admin entry!
      await tester.scrollUntilVisible(
        find.text('Admin'),
        200,
        scrollable: drawerScroll,
      );
      await tester.ensureVisible(find.text('Admin'));
      await tester.pumpAndSettle();
      expect(find.text('Admin'), findsOneWidget);

      // Open Admin Panel and verify 3 tabs render.
      await tester.tap(find.text('Admin'));
      await tester.pumpAndSettle();
      expect(find.text('Admin Panel'), findsOneWidget);
      expect(find.text('Proposals (0)'), findsOneWidget);
      expect(find.text('Catalog'), findsOneWidget);
      expect(find.text('Feedback (0)'), findsOneWidget);
      // Secret udid set must be redacted in AppLogBuffer.
      final logBuffer = AppLogBuffer.instance;
      logBuffer.clear();
      final udidRes = (await tester.runAsync(
        () => commander.execute(
          capturedRef!,
          'udid set 12345678-1234-4123-8123-123456789abc',
        ),
      ))!;
      expect(udidRes.isError, isFalse);
      final dump = logBuffer.dumpReversed();
      expect(dump, contains('udid set <redacted>'));
      expect(dump, isNot(contains('12345678-1234-4123-8123-123456789abc')));
    });

    testWidgets('play-store-rate triggers native in-app review only when supported without consuming prompt flag', (
      tester,
    ) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final bridge = _FakeReviewBridge(supported: false, launchResult: true);
      final router = createAppRouter(initialLocation: AppRoutes.top);
      addTearDown(router.dispose);
      WidgetRef? capturedRef;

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
            platformBridgeProvider.overrideWithValue(bridge),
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

      final commander = SecretCommander();
      expect(SecretCommander.helpText, isNot(contains('play-store-rate')));

      final unsupported = (await tester.runAsync(
        () => commander.execute(capturedRef!, 'play-store-rate'),
      ))!;
      expect(unsupported.isError, isTrue);
      expect(bridge.requestCalls, 0);

      bridge.supported = true;
      bridge.launchResult = true;
      final ok = (await tester.runAsync(
        () => commander.execute(capturedRef!, 'PLAY-STORE-RATE'),
      ))!;
      expect(ok.isError, isFalse);
      expect(bridge.requestCalls, 1);
      expect(
        capturedRef!.read(libraryControllerProvider).settings.ratingPromptShown,
        isFalse,
      );

      bridge.launchResult = false;
      final failed = (await tester.runAsync(
        () => commander.execute(capturedRef!, 'play-store-rate'),
      ))!;
      expect(failed.isError, isTrue);
      expect(bridge.requestCalls, 2);
    });
  });
}
