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
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/account/account_models.dart';
import 'package:songbook/features/account/account_screens.dart';
import 'package:songbook/features/account/account_service.dart';
import 'package:songbook/platform/client_info.dart';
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

  group('detectFeedbackPlatform', () {
    test('detects native Android, iOS, and desktop platforms', () {
      expect(
        detectFeedbackPlatform(
          isWeb: false,
          targetPlatform: TargetPlatform.android,
        ),
        'Android',
      );
      expect(
        detectFeedbackPlatform(
          isWeb: false,
          targetPlatform: TargetPlatform.iOS,
        ),
        'iOS',
      );
      expect(
        detectFeedbackPlatform(
          isWeb: false,
          targetPlatform: TargetPlatform.linux,
        ),
        'Linux',
      );
    });

    test('detects web desktop, web Android, and web iOS (including iPadOS)', () {
      expect(
        detectFeedbackPlatform(
          isWeb: true,
          targetPlatform: TargetPlatform.linux,
          userAgent: 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/130.0',
          maxTouchPoints: 0,
        ),
        'web desktop',
      );
      expect(
        detectFeedbackPlatform(
          isWeb: true,
          targetPlatform: TargetPlatform.android,
          userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36',
          maxTouchPoints: 5,
        ),
        'web Android',
      );
      expect(
        detectFeedbackPlatform(
          isWeb: true,
          targetPlatform: TargetPlatform.iOS,
          userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)',
          maxTouchPoints: 5,
        ),
        'web iOS',
      );
      expect(
        detectFeedbackPlatform(
          isWeb: true,
          targetPlatform: TargetPlatform.macOS,
          userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Safari/605.1.15',
          maxTouchPoints: 5,
        ),
        'web iOS',
      );
      expect(
        detectFeedbackPlatform(
          isWeb: true,
          targetPlatform: TargetPlatform.macOS,
          userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Safari/605.1.15',
          maxTouchPoints: 0,
        ),
        'web desktop',
      );
    });
  });

  group('AccountService (/accounts, /feedback, /proposals)', () {
    test('parses account, feedback threads, replies, and proposals', () async {
      final calls = <String>[];
      Map<String, Object?>? capturedFeedbackPayload;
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
          capturedFeedbackPayload = Map<String, Object?>.from(
            opts.data as Map,
          );
          return (201, {
            'thread': {
              'id': 'th-1',
              'subject': 'Bug report',
              'category': 'bug',
              'status': 'open',
              'unread_count': 0,
              'messages': [
                {
                  'id': 'm-1',
                  'author_type': 'user',
                  'author_name': 'Guitarist',
                  'body': 'Chords clipped on mobile',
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
        subject: 'Bug report',
        message: 'Chords clipped on mobile',
        category: 'bug',
      );
      expect(thread.id, 'th-1');
      expect(thread.messages.single.body, 'Chords clipped on mobile');
      final sentMeta = capturedFeedbackPayload?['metadata'] as Map?;
      expect(sentMeta, isNotNull);
      expect(sentMeta!['app_version'], kAppVersion);
      expect(sentMeta['platform'], isA<String>());
      expect((sentMeta['platform'] as String).isNotEmpty, isTrue);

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
        if (opts.path == '/accounts/me/song-requests') {
          return (200, {
            'requests': [
              {
                'id': 'req-1',
                'title': 'Hotel California',
                'artist': 'Eagles',
                'status': 'open',
                'request_count': 3,
                'requested_at': '2026-12-18T20:00:00Z',
                'last_requested_at': '2026-12-18T20:00:00Z',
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

      // Feedback screen is now dedicated to Inbox (no My Proposals tab) with anonymous notice.
      expect(find.text('Capo suggestion'), findsOneWidget);
      expect(find.text('2'), findsWidgets);
      expect(find.text('New message'), findsOneWidget);
      expect(find.textContaining('Messages are anonymous'), findsOneWidget);
      expect(find.text('My Proposals'), findsNothing);

      // Larger Feedback compose dialog shows anonymous notice and only Feedback + Bug report chips.
      await tester.tap(find.text('New message'));
      await tester.pumpAndSettle();
      expect(
        find.text('Messages are anonymous. No email needed.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ChoiceChip, 'Feedback'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Bug report'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Missing song'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Open thread detail and verify reply button state.
      await tester.tap(find.text('Capo suggestion'));
      await tester.pumpAndSettle();

      expect(find.text('Could you add capo info?'), findsOneWidget);
      expect(find.text('Thanks! We added it.'), findsOneWidget);
      final sendBtnEmpty = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.send),
      );
      expect(sendBtnEmpty.onPressed, isNull);

      await tester.enterText(find.byType(TextField), 'Awesome, thanks!');
      await tester.pumpAndSettle();
      final sendBtnReady = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.send),
      );
      expect(sendBtnReady.onPressed, isNotNull);

      // Navigate to My Proposals screen (2 tabs: My Proposals + My Requests).
      router.go(AppRoutes.proposals);
      await tester.pumpAndSettle();

      expect(find.text('Wonderwall'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('My Requests'), findsOneWidget);
      expect(find.text('Request missing song'), findsNothing);

      await tester.tap(find.text('Wonderwall'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Changes compared to "Wonderwall"'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      Navigator.of(tester.element(find.text('+1'))).pop();
      await tester.pumpAndSettle();

      // Switch to My Requests tab -> shows existing requests & Request missing song FAB.
      await tester.tap(find.text('My Requests'));
      await tester.pumpAndSettle();
      expect(find.text('Hotel California'), findsOneWidget);
      expect(find.text('Request missing song'), findsOneWidget);
    });

    testWidgets(
      'Search empty state opens Request missing song dialog, validates & trims inputs, blocks official catalog duplicates (ignoring My Songs), and shows thank-you with AI recommendation',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);

        // Seed 1 official catalog song and 1 local My Song (NOT in official catalog).
        await catalogStore.upsertSongs([
          Song(
            id: 'song-official-1',
            title: 'Wish You Were Here',
            artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
            versions: [
              SongVersion(
                id: 'ver-pf',
                songId: 'song-official-1',
                versionNumber: 1,
                isDefault: true,
                content: '[Em]So, so you think you can tell',
              ),
            ],
          ),
        ]);
        await userStore.upsertCustomSong(
          CustomSong(
            id: 'custom-only-1',
            title: 'Local Draft Song',
            artist: 'Garage Band',
            content: '[Am]Hello',
          ),
        );

        final sentRequests = <Map<String, Object?>>[];
        final dio = Dio(
          BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
        );
        dio.httpClientAdapter = _MockJsonAdapter((opts) async {
          if (opts.path == '/accounts/me/proposals') {
            return (200, {'proposals': const <Object>[], 'has_more': false});
          }
          if (opts.path == '/accounts/me/song-requests') {
            return (200, {
              'requests': [
                for (var i = 0; i < sentRequests.length; i++)
                  {
                    'id': 'req-$i',
                    'title': sentRequests[i]['title'],
                    'artist': sentRequests[i]['artist'],
                    'status': 'open',
                    'request_count': 1,
                    'requested_at': '2026-12-18T21:00:00Z',
                    'last_requested_at': '2026-12-18T21:00:00Z',
                  },
              ],
              'has_more': false,
            });
          }
          if (opts.path == '/song-requests' && opts.method == 'POST') {
            final data = (opts.data as Map).cast<String, Object?>();
            sentRequests.add(data);
            return (201, {
              'id': 'req-${sentRequests.length}',
              'title': data['title'],
              'artist': data['artist'],
              'status': 'open',
              'request_count': 1,
              'requested_at': '2026-12-18T21:00:00Z',
              'last_requested_at': '2026-12-18T21:00:00Z',
            });
          }
          return (200, const <String, Object?>{});
        });

        final router = createAppRouter(initialLocation: AppRoutes.search);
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

        // Search for something that does not exist -> "Propose a missing song" button appears.
        await tester.enterText(find.byType(TextField), 'Comfortably Numb');
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();

        expect(find.text('No matching songs'), findsOneWidget);
        expect(find.text('Propose a missing song'), findsOneWidget);

        // Tap button -> navigates to My Proposals / My Requests and opens the request dialog prefilled.
        await tester.tap(find.text('Propose a missing song'));
        await tester.pumpAndSettle();

        expect(find.text('Request a missing song'), findsOneWidget);
        final titleField = find.widgetWithText(TextField, 'Song title *');
        final artistField = find.widgetWithText(TextField, 'Artist *');
        expect(
          tester.widget<TextField>(titleField).controller?.text,
          'Comfortably Numb',
        );

        // Whitespace-only artist is rejected.
        await tester.enterText(artistField, '   ');
        await tester.tap(find.text('Send request'));
        await tester.pumpAndSettle();
        expect(
          find.text('Please enter both the song title and the artist.'),
          findsOneWidget,
        );
        expect(sentRequests, isEmpty);

        // Official catalog duplicate is blocked (no network call) and kindly reported.
        await tester.enterText(titleField, '  wish  you were here ');
        await tester.enterText(artistField, ' pink floyd ');
        await tester.tap(find.text('Send request'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('already in the official catalog'),
          findsOneWidget,
        );
        expect(find.text('Open song'), findsOneWidget);
        expect(sentRequests, isEmpty);

        // Local My Song ("Local Draft Song" / "Garage Band") is NOT in official catalog -> allowed & trimmed!
        await tester.enterText(titleField, '  Local Draft Song  ');
        await tester.enterText(artistField, '  Garage Band  ');
        await tester.tap(find.text('Send request'));
        await tester.pumpAndSettle();

        expect(sentRequests, hasLength(1));
        expect(sentRequests.first['title'], 'Local Draft Song');
        expect(sentRequests.first['artist'], 'Garage Band');

        // Thank-you dialog appears recommending adding on their own with AI tools.
        expect(find.text('Thank you for your request!'), findsOneWidget);
        expect(find.textContaining('AI tools'), findsOneWidget);
        expect(find.text('Add song myself'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'OK'));
        await tester.pumpAndSettle();

        // Sent request is now visible in My Requests tab.
        expect(find.text('Local Draft Song'), findsOneWidget);
        expect(find.textContaining('Garage Band'), findsOneWidget);
      },
    );
  });

  group('Proposal validation (format, chords, identical improvement, duplicate hash)', () {
    test('hasValidChords, computeProposalHash, and isProposalIdenticalToOriginal', () {
      const transformer = ChordsEditorTransformer(
        chordsNotation: ChordsNotation.english,
      );
      expect(transformer.hasValidChords('Just plain lyrics\nNo chords here'), isFalse);
      expect(transformer.hasValidChords('Empty [] brackets only'), isFalse);
      expect(transformer.hasValidChords('[G]Wish you were [C]here'), isTrue);

      final orig = Song(
        id: 'orig-1',
        title: 'Wonderwall',
        artists: const [Artist(id: 'a1', name: 'Oasis')],
        versions: [
          SongVersion(
            id: 'v1',
            songId: 'orig-1',
            versionNumber: 1,
            isDefault: true,
            content: '[Em7]Today is gonna be the day',
          ),
        ],
      );
      expect(
        isProposalIdenticalToOriginal(
          original: orig,
          proposedTitle: 'Wonderwall',
          proposedArtist: 'Oasis',
          proposedContent: '[Em7]Today is gonna be the day',
        ),
        isTrue,
      );
      expect(
        isProposalIdenticalToOriginal(
          original: orig,
          proposedTitle: 'Wonderwall',
          proposedArtist: 'Oasis',
          proposedContent: '[Em7]Today is gonna be the [G]day',
        ),
        isFalse,
      );

      final h1 = computeProposalHash(
        title: '  Blackbird  ',
        artist: 'The Beatles',
        content: '[G]Blackbird singing\r\n',
      );
      final h2 = computeProposalHash(
        title: 'Blackbird',
        artist: 'The Beatles',
        content: '[G]Blackbird singing',
      );
      final h3 = computeProposalHash(
        title: 'Blackbird',
        artist: 'The Beatles',
        content: '[G]Blackbird singing [C]in the dead of night',
      );
      expect(h1, h2);
      expect(h1, isNot(h3));
    });

    testWidgets(
      'blocks unformatted songs, chordless songs, unchanged improvements, and duplicate proposals by hash',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();

        await catalogStore.upsertSongs([
          Song(
            id: 'orig-ww',
            title: 'Wonderwall',
            artists: const [Artist(id: 'a1', name: 'Oasis')],
            versions: [
              SongVersion(
                id: 'v1',
                songId: 'orig-ww',
                versionNumber: 1,
                isDefault: true,
                content: '[Em7]Today is gonna be the day',
              ),
            ],
          ),
        ]);

        final submittedPayloads = <Map<String, Object?>>[];
        final serverProposals = <Map<String, Object?>>[
          {
            'id': 'p-existing',
            'title': 'Already Sent Song',
            'artist': 'Known Artist',
            'content': '[G]Already submitted [C]once',
            'status': 'proposed',
          },
        ];

        final dio = Dio(
          BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'),
        );
        dio.httpClientAdapter = _MockJsonAdapter((opts) async {
          if (opts.path == '/accounts/me/proposals') {
            return (200, {'proposals': serverProposals, 'has_more': false});
          }
          if (opts.path == '/proposals' && opts.method == 'POST') {
            final data = (opts.data as Map).cast<String, Object?>();
            submittedPayloads.add(data);
            final created = {
              'id': 'p-${submittedPayloads.length}',
              'title': data['title'],
              'artist': data['artist'],
              'content': data['content'],
              'status': 'proposed',
              'original_song_id': data['original_song_id'],
            };
            serverProposals.add(created);
            return (201, created);
          }
          return (200, const <String, Object?>{});
        });

        final router = createAppRouter(initialLocation: AppRoutes.top);
        addTearDown(router.dispose);
        BuildContext? hostContext;
        WidgetRef? hostRef;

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
              songbookDioProvider.overrideWithValue(dio),
              appRouterProvider.overrideWithValue(router),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                hostRef = ref;
                return const SongbookApp();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        hostContext = tester.element(find.byType(Scaffold).first);

        Future<void> openFor(CustomSong song) async {
          unawaited(showProposeSongDialog(hostContext!, hostRef!, song));
          await tester.pumpAndSettle();
        }

        // 1. Unformatted song (unclosed bracket) -> blocked with editor & guide buttons.
        await openFor(
          CustomSong(
            id: 'c-bad',
            title: 'Broken Song',
            artist: 'Band',
            content: '[G]Unclosed bracket [Am here',
          ),
        );
        expect(
          find.byKey(const ValueKey<String>('proposal_blocking_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Fix formatting before submitting'),
          findsOneWidget,
        );
        expect(find.text('Open Chord Format Guide'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('proposal_submit_btn')),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // 2. Song without any chords -> blocked and offers Chord Format Guide.
        await openFor(
          CustomSong(
            id: 'c-nochords',
            title: 'Lyrics Only',
            artist: 'Poet',
            content: 'Just plain lyrics without any chords',
          ),
        );
        expect(
          find.textContaining('does not contain any chords yet'),
          findsOneWidget,
        );
        expect(find.text('Open Chord Format Guide'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('proposal_submit_btn')),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // 3. Improvement identical to original catalog song -> blocked with reason.
        await openFor(
          CustomSong(
            id: 'c-same',
            title: 'Wonderwall',
            artist: 'Oasis',
            content: '[Em7]Today is gonna be the day',
            originalSongId: 'orig-ww',
          ),
        );
        expect(
          find.textContaining('No changes detected compared to the original'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('proposal_submit_btn')),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // 4. Duplicate proposal already on user's proposals list -> blocked by hash.
        await openFor(
          CustomSong(
            id: 'c-dup',
            title: 'Already Sent Song',
            artist: 'Known Artist',
            content: '[G]Already submitted [C]once',
          ),
        );
        expect(
          find.textContaining('already submitted this exact proposal'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('proposal_submit_btn')),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // 5. Valid formatted song with chords & new hash -> submits once, then blocks duplicate retry.
        final validSong = CustomSong(
          id: 'c-ok',
          title: 'Brand New Tune',
          artist: 'Indie Band',
          content: '[G]Fresh chords [D]ready to [Em]play',
        );
        await openFor(validSong);
        expect(
          find.byKey(const ValueKey<String>('proposal_blocking_banner')),
          findsNothing,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('proposal_submit_btn')),
        );
        await tester.pumpAndSettle();
        expect(submittedPayloads, hasLength(1));

        // Re-opening for the exact same song immediately blocks as duplicate!
        await openFor(validSong);
        expect(
          find.textContaining('already submitted this exact proposal'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('proposal_submit_btn')),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // 6. Formatted song with bracketed chords-above -> shows non-blocking warning, still allows submission!
        await openFor(
          CustomSong(
            id: 'c-above',
            title: 'Chords Above Song',
            artist: 'Campfire Band',
            content:
                '[G Em]\nEvery breath you take\n[C D]\nEvery move you make',
          ),
        );
        expect(
          find.byKey(const ValueKey<String>('proposal_blocking_banner')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('proposal_chords_above_warning')),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Chords appear to be on separate lines above the lyrics',
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('proposal_submit_btn')),
              )
              .onPressed,
          isNotNull,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('proposal_submit_btn')),
        );
        await tester.pumpAndSettle();
        expect(submittedPayloads, hasLength(2));
      },
    );
  });
}
