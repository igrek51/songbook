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
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/account/account_models.dart';
import 'package:songbook/features/account/account_service.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _MockJsonAdapter implements HttpClientAdapter {
  _MockJsonAdapter(this.handler);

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
  group('computeLineDiff', () {
    test('detects unchanged, removed, and added lines accurately', () {
      const oldText = '[G]Line one\n[Em]Line two\n[C]Line three';
      const newText = '[G]Line one\n[Em]Line two edited\n[C]Line three\n[D]Line four';

      final diff = computeLineDiff(oldText, newText);
      expect(
        diff.map((d) => '${d.prefix}${d.text}').toList(),
        [
          ' [G]Line one',
          '-[Em]Line two',
          '+[Em]Line two edited',
          ' [C]Line three',
          '+[D]Line four',
        ],
      );
    });
  });

  group('detectSongLanguage', () {
    test('detects Polish, German, and defaults to English while ignoring chords', () {
      expect(
        detectSongLanguage('Żółta łódź', '[Am]Płyną chmury nad łąką'),
        'pl',
      );
      expect(
        detectSongLanguage('Nie pytaj', '[G]Nie jest tak jak tylko mnie'),
        'pl',
      );
      expect(
        detectSongLanguage('Über den Wolken', '[C]Muss die Freiheit größer sein'),
        'de',
      );
      expect(
        detectSongLanguage(
          'Every Breath You Take',
          '[G]Every breath you take [Em]and every move you make',
        ),
        'en',
      );
    });
  });

  group('AccountService (/accounts, /feedback, /proposals)', () {
    test('parses account, feedback threads, replies, and proposals', () async {
      final calls = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockJsonAdapter((opts) async {
        calls.add('${opts.method} ${opts.path}');
        if (opts.path == '/accounts/me' && opts.method == 'PATCH') {
          return (200, {
            'id': 'a1' * 16,
            'display_name': (opts.data as Map)['display_name'],
            'proposal_count': 2,
            'share_count': 1,
            'unread_feedback_count': 1,
          });
        }
        if (opts.path == '/feedback/threads' && opts.method == 'POST') {
          return (201, {
            'thread': {
              'id': 'th-1',
              'subject': 'Song request',
              'category': 'missing_song',
              'status': 'open',
              'unread_count': 0,
              'messages': [
                {
                  'id': 'm-1',
                  'author_type': 'user',
                  'author_name': 'Guitarist',
                  'body': 'Please add Blackbird',
                },
              ],
            },
          });
        }
        if (opts.path == '/feedback/threads/th-1/read') {
          return (200, {'updated': 1});
        }
        if (opts.path == '/proposals' && opts.method == 'POST') {
          return (201, {
            'id': 'prop-1',
            'title': 'Blackbird',
            'artist': 'The Beatles',
            'content': '[G]Blackbird singing',
            'language': 'en',
            'status': 'proposed',
          });
        }
        throw StateError('Unexpected ${opts.method} ${opts.path}');
      });

      final service = AccountService(dio);
      final profile = await service.updateDisplayName('Guitarist');
      expect(profile.displayName, 'Guitarist');
      expect(profile.unreadFeedbackCount, 1);

      final thread = await service.createFeedbackThread(
        subject: 'Song request',
        message: 'Please add Blackbird',
        category: 'missing_song',
      );
      expect(thread.id, 'th-1');
      expect(thread.messages.single.body, 'Please add Blackbird');

      final updated = await service.markFeedbackThreadRead('th-1');
      expect(updated, 1);

      final proposal = await service.submitProposal(
        title: 'Blackbird',
        artist: 'The Beatles',
        content: '[G]Blackbird singing',
        language: 'en',
      );
      expect(proposal.id, 'prop-1');
      expect(proposal.isPending, isTrue);
      expect(calls, contains('POST /proposals'));
    });

    test('parses API v2 last_message_at and submitted_at timestamps', () {
      final thread = FeedbackThreadSummary.fromJson({
        'id': 'th-ts',
        'subject': 'Timing',
        'category': 'feedback',
        'status': 'open',
        'created_at': '2026-12-01T10:00:00Z',
        'last_message_at': '2026-12-05T15:30:00Z',
        'unread_count': 1,
      });
      expect(thread.updatedAt, DateTime.utc(2026, 12, 5, 15, 30));

      final proposal = SongProposal.fromJson({
        'id': 'prop-ts',
        'title': 'Test Song',
        'artist': 'Test Artist',
        'content': '[G]Test',
        'status': 'proposed',
        'submitted_at': '2026-12-06T08:15:00Z',
      });
      expect(proposal.createdAt, DateTime.utc(2026, 12, 6, 8, 15));
    });
  });

  group('FeedbackInboxScreen UI', () {
    testWidgets('shows Inbox tab with unread count and My Proposals tab with diff', (
      tester,
    ) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);

      await catalogStore.upsertSongs([
        Song(
          id: 'song-orig-1',
          title: 'Wonderwall',
          artists: const [Artist(id: 'a1', name: 'Oasis')],
          versions: [
            SongVersion(
              id: 'v1',
              songId: 'song-orig-1',
              versionNumber: 1,
              isDefault: true,
              content: '[Em7]Today is gonna be the day',
            ),
          ],
        ),
      ]);

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockJsonAdapter((opts) async {
        if (opts.path == '/feedback/threads') {
          return (200, {
            'threads': [
              {
                'id': 'th-10',
                'subject': 'Capo suggestion',
                'category': 'feedback',
                'status': 'open',
                'unread_count': 2,
                'last_message_preview': 'Thanks! We added it.',
              },
            ],
            'unread_total': 2,
            'has_more': false,
          });
        }
        if (opts.path == '/feedback/threads/th-10' && opts.method == 'GET') {
          return (200, {
            'id': 'th-10',
            'subject': 'Capo suggestion',
            'category': 'feedback',
            'status': 'open',
            'unread_count': 0,
            'messages': [
              {
                'id': 'm-1',
                'author_type': 'user',
                'author_name': 'Me',
                'body': 'Could you add capo info?',
              },
              {
                'id': 'm-2',
                'author_type': 'admin',
                'author_name': 'igrek',
                'body': 'Thanks! We added it.',
              },
            ],
          });
        }
        if (opts.path == '/accounts/me/proposals') {
          return (200, {
            'proposals': [
              {
                'id': 'p-10',
                'title': 'Wonderwall',
                'artist': 'Oasis',
                'content': '[Em7]Today is gonna be the day\n[G]That they throw it back to you',
                'status': 'proposed',
                'original_song_id': 'song-orig-1',
              },
            ],
            'has_more': false,
          });
        }
        return (200, const <String, Object?>{});
      });

      final router = createAppRouter(initialLocation: AppRoutes.feedback);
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
            songbookDioProvider.overrideWithValue(dio),
            appRouterProvider.overrideWithValue(router),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Capo suggestion'), findsOneWidget);
      expect(find.text('2'), findsWidgets);
      // New message FAB is visible on Inbox tab.
      expect(find.text('New message'), findsOneWidget);

      await tester.tap(find.text('My Proposals'));
      await tester.pumpAndSettle();

      // New message FAB hides on My Proposals tab.
      expect(find.text('New message'), findsNothing);
      expect(find.text('Wonderwall'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);

      await tester.tap(find.text('Wonderwall'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Changes compared to "Wonderwall"'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);

      // Dismiss proposal details sheet, return to Inbox, and open thread detail.
      Navigator.of(tester.element(find.text('+1'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(find.text('New message'), findsOneWidget);

      await tester.tap(find.text('Capo suggestion'));
      await tester.pumpAndSettle();

      expect(find.text('Could you add capo info?'), findsOneWidget);
      expect(find.text('Thanks! We added it.'), findsOneWidget);
      // Send button is disabled while reply text is empty.
      final sendBtnEmpty = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.send),
      );
      expect(sendBtnEmpty.onPressed, isNull);

      // Typing enables the Send button.
      await tester.enterText(find.byType(TextField), 'Awesome, thanks!');
      await tester.pumpAndSettle();
      final sendBtnReady = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.send),
      );
      expect(sendBtnReady.onPressed, isNotNull);
    });
  });
}
