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
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/admin/admin_proposal_editor_screen.dart';
import 'package:songbook/features/admin/admin_service.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

void main() {
  testWidgets('SongEditorScreen [] button restores focus and places cursor inside brackets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);

    final router = createAppRouter(initialLocation: '/editor/new');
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

    final lyricsFieldFinder = find.byType(TextField);
    expect(lyricsFieldFinder, findsOneWidget);
    final lyricsField = tester.widget<TextField>(lyricsFieldFinder);
    lyricsField.controller!.value = const TextEditingValue(
      text: 'Hello world',
      selection: TextSelection.collapsed(offset: 6),
    );
    // Deliberately unfocus before tapping []
    lyricsField.focusNode!.unfocus();
    await tester.pumpAndSettle();
    expect(lyricsField.focusNode!.hasFocus, isFalse);

    await tester.tap(find.byKey(const ValueKey<String>('editor_wrap_brackets_btn')));
    await tester.pumpAndSettle();

    expect(lyricsField.controller!.text, 'Hello []world');
    expect(lyricsField.focusNode!.hasFocus, isTrue);
    expect(lyricsField.controller!.selection, const TextSelection.collapsed(offset: 7));
  });

  testWidgets('AdminProposalEditorScreen has full My Songs editor tools including existing-chord quick insert chips', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);

    final proposal = AdminProposal(
      id: 'prop-1',
      title: 'Campfire Proposal',
      artist: 'Brand New Artist',
      content: 'Oh can\'t you [C]see, you belong to [G]me\nNext line ',
      source: 'user',
      status: 'pending',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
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

    // Full My Songs toolbar actions are present
    expect(find.text('[ ]'), findsOneWidget);
    expect(find.text('Detect & Inline'), findsOneWidget);
    expect(find.text('Tools'), findsOneWidget);
    expect(find.text('AI Helper'), findsOneWidget);
    expect(find.text('+ Tab'), findsOneWidget);

    // Existing chords from proposal lyrics appear as 1-tap insertion chips!
    expect(find.text('[C]'), findsOneWidget);
    expect(find.text('[G]'), findsOneWidget);

    final contentField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('admin_proposal_content_field')),
    );
    contentField.controller!.selection = TextSelection.collapsed(
      offset: contentField.controller!.text.length,
    );

    // Tapping existing chord chip [C] inserts [C] at cursor and restores focus!
    await tester.tap(find.text('[C]'));
    await tester.pumpAndSettle();
    expect(contentField.controller!.text, endsWith('Next line [C]'));
    expect(contentField.focusNode!.hasFocus, isTrue);

    // Missing artist creation prompt is still available via AdminArtistPicker!
    expect(find.textContaining('Create'), findsWidgets);
  });
}
