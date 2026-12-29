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
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/admin/admin_artist_picker.dart';
import 'package:songbook/features/admin/admin_proposal_editor_screen.dart';
import 'package:songbook/features/admin/admin_service.dart';
import 'package:songbook/features/admin/admin_song_editor_screen.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _CapturingMockAdapter implements HttpClientAdapter {
  _CapturingMockAdapter(this.handler);

  final Future<(int, Map<String, Object?>)> Function(
    RequestOptions opts,
    Map<String, Object?>? body,
  )
  handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, Object?>? parsedBody;
    if (options.data is Map) {
      parsedBody = (options.data as Map).map((k, v) => MapEntry(k.toString(), v));
    }
    final (status, body) = await handler(options, parsedBody);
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
  group('Admin editing tools (Proposal Review, Official Song Editor, History & Requests)', () {
    testWidgets(
      'Proposal Review workspace edits lyrics/chords, matches diacritic-free artist, and approves with content & note',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        await DeviceIdentityService(kv).setAdminToken('valid-admin-token');

        await catalogStore.upsertArtists(const [
          Artist(id: 'art-dzem', name: 'Dżem'),
        ]);
        await catalogStore.upsertSongs([
          Song(
            id: 'song-existing',
            title: 'List do M.',
            artists: const [Artist(id: 'art-dzem', name: 'Dżem')],
            versions: [
              SongVersion(
                id: 'ver-existing',
                songId: 'song-existing',
                versionNumber: 1,
                isDefault: true,
                language: 'pl',
                content: '[Cm]Mamo, piszę do Ciebie',
              ),
            ],
          ),
        ]);

        Map<String, Object?>? approvedPayload;
        final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
        dio.httpClientAdapter = _CapturingMockAdapter((opts, body) async {
          if (opts.path == '/admin/me') {
            return (200, {
              'id': 'tok-1',
              'name': 'admin-dev',
              'scopes': ['proposals:review', 'songs:write', 'feedback:reply'],
              'created_at': '2026-12-01T00:00:00Z',
            });
          }
          if (opts.path == '/admin/proposals') {
            return (200, {
              'proposals': [
                {
                  'id': 'prop-whisky',
                  'title': 'Whisky',
                  'artist': 'Dzem',
                  'content': '[A]Rough draft line',
                  'language': 'pl',
                  'status': 'proposed',
                  'source': 'app',
                  'submitted_at': '2026-12-19T12:00:00Z',
                  'updated_at': '2026-12-19T12:00:00Z',
                },
              ],
              'has_more': false,
            });
          }
          if (opts.path == '/admin/proposals/prop-whisky/approve') {
            approvedPayload = body;
            return (200, {
              'id': 'prop-whisky',
              'title': body?['title'] ?? 'Whisky',
              'artist': 'Dżem',
              'content': body?['content'] ?? '',
              'language': 'pl',
              'status': 'approved',
              'reviewer_note': body?['reviewer_note'],
              'source': 'app',
              'submitted_at': '2026-12-19T12:00:00Z',
              'updated_at': '2026-12-19T12:05:00Z',
            });
          }
          if (opts.path == '/admin/song-requests') {
            return (200, {'requests': <Object?>[], 'has_more': false});
          }
          if (opts.path == '/admin/feedback/threads') {
            return (200, {'threads': <Object?>[], 'has_more': false});
          }
          if (opts.path.startsWith('/catalog')) {
            return (503, const <String, Object?>{'detail': 'Offline in test'});
          }
          return (200, const <String, Object?>{});
        });

        final router = createAppRouter(initialLocation: AppRoutes.admin);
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
              songbookDioProvider.overrideWithValue(dio),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Tap the pending proposal -> opens full-screen Proposal Review & Edit workspace.
        await tester.tap(find.text('Whisky'));
        await tester.pumpAndSettle();
        expect(find.text('Review & Edit Proposal'), findsOneWidget);

        // Diacritic-free "Dzem" auto-matched to official artist pill "Dżem"!
        expect(
          find.descendant(
            of: find.byType(AdminArtistPicker),
            matching: find.text('Dżem'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('admin_artist_remove_0')),
          findsOneWidget,
        );

        // Edit lyrics/chords content and add reviewer note before approving.
        await tester.enterText(
          find.byKey(const ValueKey<String>('admin_proposal_content_field')),
          '[A]Polished [D]Whisky [E]chords',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('admin_proposal_reviewer_note_field')),
          'Fixed chord placement',
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('admin_proposal_approve_btn')),
        );
        await tester.pumpAndSettle();

        expect(approvedPayload, isNotNull);
        expect(approvedPayload!['content'], '[A]Polished [D]Whisky [E]chords');
        expect(approvedPayload!['artist_ids'], ['art-dzem']);
        expect(approvedPayload!['reviewer_note'], 'Fixed chord placement');
      },
    );

    testWidgets(
      'Song Preview opens Admin Official Song Editor in-place, confirms with diff & change note, updates locally, and supports History revert',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        await DeviceIdentityService(kv).setAdminToken('valid-admin-token');

        await catalogStore.upsertArtists(const [
          Artist(id: 'art-pf', name: 'Pink Floyd'),
        ]);
        await catalogStore.upsertSongs([
          Song(
            id: 'song-wish',
            title: 'Wish You Were Here',
            artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
            versions: [
              SongVersion(
                id: 'ver-wish-1',
                songId: 'song-wish',
                versionNumber: 1,
                isDefault: true,
                language: 'en',
                content: '[C]So, so you think you can [D]tell',
              ),
            ],
          ),
        ]);

        Map<String, Object?>? putPayload;
        var revertedCalled = false;

        final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
        dio.httpClientAdapter = _CapturingMockAdapter((opts, body) async {
          if (opts.path == '/admin/me') {
            return (200, {
              'id': 'tok-1',
              'name': 'admin-dev',
              'scopes': ['proposals:review', 'songs:write', 'feedback:reply'],
              'created_at': '2026-12-01T00:00:00Z',
            });
          }
          if (opts.method == 'PUT' && opts.path == '/admin/songs/song-wish') {
            putPayload = body;
            return (200, {
              'id': 'song-wish',
              'title': body?['title'] ?? 'Wish You Were Here',
              'artists': [
                {'id': 'art-pf', 'name': 'Pink Floyd'},
              ],
              'default_version_id': 'ver-wish-1',
              'versions': [
                {
                  'id': 'ver-wish-1',
                  'version_number': 1,
                  'is_default': true,
                  'language': 'en',
                  'content': '[C]So, so you think you can [D]tell\n[Am]Heaven from [G]hell',
                  'metadata': {'chords_notation': 3},
                },
              ],
            });
          }
          if (opts.path == '/admin/songs/song-wish/history') {
            return (200, {
              'entries': [
                {
                  'id': 'hist-1',
                  'song_id': 'song-wish',
                  'action': 'update',
                  'catalog_revision': 1150,
                  'admin_token_name': 'admin-dev',
                  'change_note': 'Added second line',
                  'before_snapshot': {
                    'title': 'Wish You Were Here',
                    'versions': [
                      {
                        'id': 'ver-wish-1',
                        'is_default': true,
                        'content': '[C]So, so you think you can [D]tell',
                      },
                    ],
                  },
                  'after_snapshot': {
                    'title': 'Wish You Were Here',
                    'versions': [
                      {
                        'id': 'ver-wish-1',
                        'is_default': true,
                        'content': '[C]So, so you think you can [D]tell\n[Am]Heaven from [G]hell',
                      },
                    ],
                  },
                  'created_at': '2026-12-19T13:00:00Z',
                },
              ],
            });
          }
          if (opts.path == '/admin/songs/song-wish/revert/hist-1') {
            revertedCalled = true;
            return (200, {
              'id': 'song-wish',
              'title': 'Wish You Were Here',
              'artists': [
                {'id': 'art-pf', 'name': 'Pink Floyd'},
              ],
              'default_version_id': 'ver-wish-1',
              'versions': [
                {
                  'id': 'ver-wish-1',
                  'version_number': 1,
                  'is_default': true,
                  'language': 'en',
                  'content': '[C]So, so you think you can [D]tell',
                  'metadata': {'chords_notation': 3},
                },
              ],
            });
          }
          if (opts.path.startsWith('/catalog')) {
            return (503, const <String, Object?>{'detail': 'Offline in test'});
          }
          return (200, const <String, Object?>{});
        });

        final router = createAppRouter(initialLocation: '/song/public/song-wish');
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
              songbookDioProvider.overrideWithValue(dio),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Open Song Preview overflow menu -> tap "[Admin] Edit official song".
        await tester.tap(find.byTooltip('More options'));
        await tester.pumpAndSettle();
        expect(find.text('[Admin] Edit official song'), findsOneWidget);
        await tester.tap(find.text('[Admin] Edit official song'));
        await tester.pumpAndSettle();

        expect(find.text('Edit Official Song'), findsOneWidget);

        // Open Update History sheet and revert to before snapshot!
        await tester.tap(
          find.byKey(const ValueKey<String>('admin_song_history_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Official Update History'), findsOneWidget);
        expect(find.text('Added second line'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('admin_revert_before_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Revert'));
        await tester.pumpAndSettle();
        expect(revertedCalled, isTrue);

        // Now edit lyrics in-place and confirm via Pre-Save Diff dialog with change note.
        await tester.enterText(
          find.byKey(const ValueKey<String>('admin_song_content_field')),
          '[C]So, so you think you can [D]tell\n[Am]Heaven from [G]hell',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('admin_song_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Review & Save Official Update'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey<String>('admin_save_change_note_field')),
          'Added second line',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('admin_confirm_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(putPayload, isNotNull);
        expect(putPayload!['change_note'], 'Added second line');
        expect(putPayload!['artist_ids'], ['art-pf']);

        // Local Drift CatalogStore immediately has the updated official content!
        final savedLocal = await catalogStore.getSongById('song-wish');
        expect(
          savedLocal?.defaultVersion?.content,
          contains('[Am]Heaven from [G]hell'),
        );
      },
    );

    testWidgets(
      'Admin Requests tab lists missing song requests by votes and 1-tap Create fulfills request',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        await DeviceIdentityService(kv).setAdminToken('valid-admin-token');

        Map<String, Object?>? createPayload;
        final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
        dio.httpClientAdapter = _CapturingMockAdapter((opts, body) async {
          if (opts.path == '/admin/me') {
            return (200, {
              'id': 'tok-1',
              'name': 'admin-dev',
              'scopes': ['proposals:review', 'songs:write', 'feedback:reply'],
              'created_at': '2026-12-01T00:00:00Z',
            });
          }
          if (opts.path == '/admin/proposals') {
            return (200, {'proposals': <Object?>[], 'has_more': false});
          }
          if (opts.path == '/admin/song-requests') {
            return (200, {
              'requests': [
                {
                  'id': 'req-42',
                  'title': 'Hotel California',
                  'artist': 'Eagles',
                  'status': 'open',
                  'request_count': 7,
                  'requested_at': '2026-12-18T10:00:00Z',
                  'last_requested_at': '2026-12-19T10:00:00Z',
                },
              ],
              'has_more': false,
            });
          }
          if (opts.method == 'POST' && opts.path == '/admin/songs') {
            createPayload = body;
            return (201, {
              'id': 'song-hotel',
              'title': body?['title'] ?? 'Hotel California',
              'artists': <Object?>[],
              'default_version_id': 'ver-hotel-1',
              'versions': [
                {
                  'id': 'ver-hotel-1',
                  'version_number': 1,
                  'is_default': true,
                  'language': 'en',
                  'content': '[Bm]On a dark desert highway',
                  'metadata': {'chords_notation': 3},
                },
              ],
            });
          }
          if (opts.path == '/admin/feedback/threads') {
            return (200, {'threads': <Object?>[], 'has_more': false});
          }
          if (opts.path.startsWith('/catalog')) {
            return (503, const <String, Object?>{'detail': 'Offline in test'});
          }
          return (200, const <String, Object?>{});
        });

        final router = createAppRouter(initialLocation: AppRoutes.admin);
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
              songbookDioProvider.overrideWithValue(dio),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Requests tab -> see "Hotel California" with 7 votes -> tap Create.
        await tester.tap(find.text('Requests (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Hotel California'), findsOneWidget);
        expect(find.text('7'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('admin_req_create_req-42')),
        );
        await tester.pumpAndSettle();
        expect(find.text('New Official Song'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey<String>('admin_song_content_field')),
          '[Bm]On a dark desert highway',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('admin_song_save_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('admin_confirm_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(createPayload, isNotNull);
        expect(createPayload!['title'], 'Hotel California');
        expect(createPayload!['fulfill_request_id'], 'req-42');
      },
    );

    testWidgets(
      'AdminProposalEditorScreen safely ignores out-of-range and non-integer key/capo metadata',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);

        for (final badMeta in const <Map<String, Object?>>[
          {'key': -1, 'capo': 0},
          {'key': 12, 'capo': 13},
          {'key': 2.5, 'capo': double.infinity},
          {'key': double.nan, 'capo': '3'},
        ]) {
          final proposal = AdminProposal(
            id: 'prop-bad',
            title: 'Bad Metadata Song',
            content: '[C]Test line',
            status: 'proposed',
            source: 'app',
            metadata: badMeta,
          );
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
              ],
              child: MaterialApp(
                home: AdminProposalEditorScreen(proposal: proposal),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Failed for $badMeta');
        }
      },
    );

    testWidgets(
      'AdminSongEditorScreen prompts before discarding unsaved edits on version switch and PopScope back',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);

        final twoVersionSong = Song(
          id: 'song-2ver',
          title: 'Two Version Song',
          artists: const [Artist(id: 'art-1', name: 'Tester')],
          defaultVersionId: 'v1',
          versions: [
            SongVersion(
              id: 'v1',
              songId: 'song-2ver',
              versionNumber: 1,
              isDefault: true,
              language: 'en',
              content: '[C]Version one lyrics',
            ),
            SongVersion(
              id: 'v2',
              songId: 'song-2ver',
              versionNumber: 2,
              isDefault: false,
              language: 'en',
              content: '[G]Version two lyrics',
            ),
          ],
        );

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
            ],
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => openAdminOfficialSongEditor(
                      context,
                      song: twoVersionSong,
                    ),
                    child: const Text('Open Editor'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Editor'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Official Song'), findsOneWidget);

        // Expand metadata to expose version ChoiceChips and metadata fields.
        await tester.tap(find.byKey(const ValueKey<String>('admin_metadata_toggle')));
        await tester.pumpAndSettle();

        // Dirty a non-lyrics metadata field (Tempo BPM).
        await tester.enterText(
          find.widgetWithText(TextField, 'Tempo (BPM)'),
          '120',
        );
        await tester.pumpAndSettle();

        // Tapping v2 ChoiceChip prompts Keep editing / Discard.
        final v2Chip = find.widgetWithText(ChoiceChip, 'v2');
        await tester.ensureVisible(v2Chip);
        await tester.pumpAndSettle();
        await tester.tap(v2Chip);
        await tester.pumpAndSettle();
        expect(find.text('Discard unsaved changes?'), findsOneWidget);

        // Keep editing retains v1 content and tempo edit.
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.byKey(const ValueKey<String>('admin_song_content_field')),
              )
              .controller!
              .text,
          '[C]Version one lyrics',
        );
        expect(
          tester
              .widget<TextField>(find.widgetWithText(TextField, 'Tempo (BPM)'))
              .controller!
              .text,
          '120',
        );

        // Choosing Discard switches to v2 and clears dirty state.
        await tester.ensureVisible(v2Chip);
        await tester.pumpAndSettle();
        await tester.tap(v2Chip);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.byKey(const ValueKey<String>('admin_song_content_field')),
              )
              .controller!
              .text,
          '[G]Version two lyrics',
        );

        // Dirty lyrics again and attempt to pop via back button (PopScope).
        await tester.enterText(
          find.byKey(const ValueKey<String>('admin_song_content_field')),
          '[G]Modified v2 lyrics',
        );
        await tester.pumpAndSettle();

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Unsaved changes'), findsOneWidget);
        expect(find.text('Save'), findsWidgets);

        // Cancel stays in editor.
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Official Song'), findsOneWidget);

        // Back -> Discard exits editor cleanly.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Discard'));
        await tester.pumpAndSettle();
        expect(find.text('Open Editor'), findsOneWidget);
      },
    );

    testWidgets(
      'Admin proposals list and review screen warn when a pending new-song proposal already exists in catalog',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        await DeviceIdentityService(kv).setAdminToken('valid-admin-token');

        await catalogStore.upsertArtists(const [
          Artist(id: 'art-pf', name: 'Pink Floyd'),
          Artist(id: 'art-dzem', name: 'Dżem'),
        ]);
        await catalogStore.upsertSongs([
          Song(
            id: 'song-list',
            title: 'List do M.',
            artists: const [Artist(id: 'art-dzem', name: 'Dżem')],
            versions: [
              SongVersion(
                id: 'ver-list',
                songId: 'song-list',
                versionNumber: 1,
                isDefault: true,
                language: 'pl',
                content: '[Cm]Mamo',
              ),
            ],
          ),
          Song(
            id: 'song-wish',
            title: 'Wish You Were Here',
            artists: const [
              Artist(id: 'art-pf', name: 'Pink Floyd'),
              Artist(id: 'art-dzem', name: 'Dżem'),
            ],
            versions: [
              SongVersion(
                id: 'ver-wish',
                songId: 'song-wish',
                versionNumber: 1,
                isDefault: true,
                language: 'en',
                content: '[G]So, so you think',
              ),
            ],
          ),
        ]);

        final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
        dio.httpClientAdapter = _CapturingMockAdapter((opts, body) async {
          if (opts.path == '/admin/me') {
            return (200, {
              'id': 'tok-1',
              'name': 'admin-dev',
              'scopes': ['proposals:review', 'songs:write', 'feedback:reply'],
              'created_at': '2026-12-01T00:00:00Z',
            });
          }
          if (opts.path == '/admin/proposals') {
            return (200, {
              'proposals': [
                {
                  'id': 'prop-dup-pending',
                  'title': 'list do m.',
                  'artist': 'dzem',
                  'content': '[Cm]Mamo updated',
                  'language': 'pl',
                  'status': 'proposed',
                  'source': 'app',
                  'submitted_at': '2026-12-29T12:00:00Z',
                  'updated_at': '2026-12-29T12:00:00Z',
                },
                {
                  'id': 'prop-dup-multi',
                  'title': 'wish you were here',
                  'artist': 'Dżem, Pink Floyd',
                  'content': '[G]So, so you think',
                  'language': 'en',
                  'status': 'proposed',
                  'source': 'app',
                  'submitted_at': '2026-12-29T12:05:00Z',
                  'updated_at': '2026-12-29T12:05:00Z',
                },
                {
                  'id': 'prop-approved',
                  'title': 'List do M.',
                  'artist': 'Dżem',
                  'content': '[Cm]Mamo',
                  'language': 'pl',
                  'status': 'approved',
                  'source': 'app',
                  'submitted_at': '2026-12-28T12:00:00Z',
                  'updated_at': '2026-12-28T12:00:00Z',
                },
              ],
              'has_more': false,
            });
          }
          if (opts.path == '/admin/song-requests') {
            return (200, {'requests': <Object?>[], 'has_more': false});
          }
          if (opts.path == '/admin/feedback/threads') {
            return (200, {'threads': <Object?>[], 'has_more': false});
          }
          if (opts.path.startsWith('/catalog')) {
            return (503, const <String, Object?>{'detail': 'Offline in test'});
          }
          return (200, const <String, Object?>{});
        });

        final router = createAppRouter(initialLocation: AppRoutes.admin);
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
              songbookDioProvider.overrideWithValue(dio),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Pending lowercased/diacritic-free & reordered multi-artist proposals warn on list.
        expect(
          find.text('Already in catalog: "List do M." (Dżem)'),
          findsOneWidget,
        );
        expect(
          find.text('Already in catalog: "Wish You Were Here" (Pink Floyd, Dżem)'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.warning_amber_rounded), findsNWidgets(2));

        // Opening the proposal shows the review warning banner and allows linking.
        await tester.tap(find.text('list do m.'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('admin_proposal_duplicate_warning')),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Official catalog already has "List do M." (Dżem)',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Link song'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('admin_proposal_duplicate_warning')),
          findsNothing,
        );
        expect(
          find.text('Updating official: "List do M."'),
          findsOneWidget,
        );
      },
    );
  });
}
