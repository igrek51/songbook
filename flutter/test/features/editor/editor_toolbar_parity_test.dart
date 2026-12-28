import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
import 'package:songbook/features/admin/admin_artist_picker.dart';
import 'package:songbook/features/admin/admin_proposal_editor_screen.dart';
import 'package:songbook/features/admin/admin_service.dart';
import 'package:songbook/features/editor/lyrics_editor_toolbar.dart';
import 'package:songbook/platform/secure_kv.dart';

class _SignedInAdminAuthNotifier extends AdminAuthNotifier {
  @override
  AdminAuthState build() => AdminAuthState(
    tokenInfo: AdminTokenInfo(
      id: 'admin-1',
      name: 'Test Admin',
      scopes: const ['songs:write', 'proposals:review'],
    ),
  );
}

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

    final wrapBtn = find.byKey(const ValueKey<String>('editor_wrap_brackets_btn'));
    await tester.ensureVisible(wrapBtn);
    await tester.pumpAndSettle();
    await tester.tap(wrapBtn);
    await tester.pumpAndSettle();

    expect(lyricsField.controller!.text, 'Hello []world');
    expect(lyricsField.focusNode!.hasFocus, isTrue);
    expect(lyricsField.controller!.selection, const TextSelection.collapsed(offset: 7));
  });

  testWidgets(
    'My Songs editor toolbar has exact button order, horizontal scrolling, working Reformat/Select Line/Duplicate/Copy/Paste, and bottom validation banner visible above mobile keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String clipboardText = '';
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            clipboardText = (args['text'] as String?) ?? '';
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': clipboardText};
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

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

      // 1. Metadata button renamed to "Edit metadata"
      expect(find.text('Edit metadata'), findsOneWidget);

      // 2. Toolbar is horizontally scrollable and buttons appear in exact order
      final scrollFinder = find.byKey(
        const ValueKey<String>('editor_toolbar_scroll'),
      );
      expect(scrollFinder, findsOneWidget);
      final scrollWidget = tester.widget<SingleChildScrollView>(scrollFinder);
      expect(scrollWidget.scrollDirection, Axis.horizontal);

      // Scroll arrows are desktop-only (hidden on Android/mobile).
      expect(
        find.byKey(const ValueKey<String>('editor_toolbar_scroll_left_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('editor_toolbar_scroll_right_btn')),
        findsNothing,
      );

      // AI Composer is visible for regular (non-admin) users too.
      expect(
        find.byKey(const ValueKey<String>('editor_ai_helper_btn')),
        findsOneWidget,
      );
      expect(find.text('AI Composer'), findsOneWidget);

      const expectedKeys = <String>[
        'editor_undo_btn',
        'editor_redo_btn',
        'editor_tools_btn',
        'editor_reformat_btn',
        'editor_detect_inline_btn',
        'editor_ai_helper_btn',
        'editor_add_tab_btn',
        'editor_wrap_brackets_btn',
        'editor_open_bracket_btn',
        'editor_cursor_left_btn',
        'editor_cursor_right_btn',
        'editor_duplicate_btn',
        'editor_select_line_btn',
        'editor_copy_btn',
        'editor_paste_btn',
        'editor_delete_btn',
      ];
      double prevX = double.negativeInfinity;
      for (final keyName in expectedKeys) {
        final finder = find.byKey(ValueKey<String>(keyName));
        expect(finder, findsOneWidget);
        final x = tester.getTopLeft(finder).dx;
        expect(
          x,
          greaterThan(prevX),
          reason: '$keyName should be strictly to the right of previous button',
        );
        prevX = x;
      }

      // Helper to scroll horizontally to a toolbar button and tap it.
      Future<void> tapToolbar(String keyName) async {
        final finder = find.byKey(ValueKey<String>(keyName));
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final lyricsFinder = find.byType(TextField);
      final lyricsField = tester.widget<TextField>(lyricsFinder);
      final ctrl = lyricsField.controller!;

      // 3. Validation error bar appears BELOW lyrics editor without shifting its top edge,
      // and stays visible above mobile virtual keyboard when viewInsets.bottom > 0.
      await tester.enterText(lyricsFinder, '[Am]Good line');
      await tester.pumpAndSettle();
      final topBeforeError = tester.getTopLeft(lyricsFinder).dy;
      await tester.enterText(lyricsFinder, '[Am]Good line\n[G broken');
      await tester.pumpAndSettle();

      final bannerFinder = find.byKey(
        const ValueKey<String>('editor_validation_banner'),
      );
      expect(bannerFinder, findsOneWidget);
      final topAfterError = tester.getTopLeft(lyricsFinder).dy;
      expect(topAfterError, equals(topBeforeError));
      expect(
        tester.getTopLeft(bannerFinder).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(lyricsFinder).dy),
      );

      // Simulate mobile virtual keyboard (300px tall at bottom)
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      final bannerRectWithKeyboard = tester.getRect(bannerFinder);
      expect(bannerRectWithKeyboard.top, greaterThanOrEqualTo(0));
      expect(bannerRectWithKeyboard.bottom, lessThanOrEqualTo(844 - 300 + 0.5));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      // 4. Reformat button cleans up whitespace & trailing spaces; when already
      // formatted it shows a snackbar without focusing the text field.
      await tester.enterText(lyricsFinder, '[Am]Hello   world   \n\n\n[G]Line two  ');
      await tester.pumpAndSettle();
      await tapToolbar('editor_reformat_btn');
      expect(ctrl.text, '[Am]Hello world\n\n[G]Line two');

      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tapToolbar('editor_reformat_btn');
      expect(find.text('Formatting is all good'), findsOneWidget);
      expect(
        tester.widget<TextField>(lyricsFinder).focusNode?.hasFocus ?? false,
        isFalse,
      );

      // 5. Select Line selects current line and expands to full lines on second tap
      ctrl.value = const TextEditingValue(
        text: 'First line\nSecond line\nThird line',
        selection: TextSelection.collapsed(offset: 3),
      );
      await tester.pump();
      await tapToolbar('editor_select_line_btn');
      expect(ctrl.selection, const TextSelection(baseOffset: 0, extentOffset: 11));
      await tapToolbar('editor_select_line_btn');
      expect(ctrl.selection, const TextSelection(baseOffset: 0, extentOffset: 23));

      // 6. Duplicate repeats selected lines below (and current line when collapsed)
      await tapToolbar('editor_duplicate_btn');
      expect(
        ctrl.text,
        'First line\nSecond line\nFirst line\nSecond line\nThird line',
      );

      ctrl.value = const TextEditingValue(
        text: 'Alpha\nBeta',
        selection: TextSelection.collapsed(offset: 2),
      );
      await tester.pump();
      await tapToolbar('editor_duplicate_btn');
      expect(ctrl.text, 'Alpha\nAlpha\nBeta');

      // 7. Copy copies selection to clipboard & Paste inserts clipboard at cursor
      ctrl.value = const TextEditingValue(
        text: 'Hello [Am]world',
        selection: TextSelection(baseOffset: 6, extentOffset: 10),
      );
      await tester.pump();
      await tapToolbar('editor_copy_btn');
      expect(clipboardText, '[Am]');

      ctrl.selection = const TextSelection.collapsed(offset: 0);
      await tester.pump();
      await tapToolbar('editor_paste_btn');
      expect(ctrl.text, '[Am]Hello [Am]world');

      // 8. Delete removes selection when highlighted, or current line when collapsed.
      ctrl.value = const TextEditingValue(
        text: '[Am]Hello [Am]world\nSecond line',
        selection: TextSelection(baseOffset: 0, extentOffset: 4),
      );
      await tester.pump();
      await tapToolbar('editor_delete_btn');
      expect(ctrl.text, 'Hello [Am]world\nSecond line');

      ctrl.selection = const TextSelection.collapsed(offset: 3);
      await tester.pump();
      await tapToolbar('editor_delete_btn');
      expect(ctrl.text, 'Second line');
    },
  );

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
    expect(find.text('AI Composer'), findsOneWidget);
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

  testWidgets('SongEditorScreen places AI Composer button between Detect & Inline and + Tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 840);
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
          adminAuthProvider.overrideWith(_SignedInAdminAuthNotifier.new),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();

    final detectBtn = find.byKey(
      const ValueKey<String>('editor_detect_inline_btn'),
    );
    final aiBtn = find.byKey(const ValueKey<String>('editor_ai_helper_btn'));
    final tabBtn = find.byKey(const ValueKey<String>('editor_add_tab_btn'));
    expect(aiBtn, findsOneWidget);
    expect(
      tester.getTopLeft(aiBtn).dx,
      greaterThan(tester.getTopLeft(detectBtn).dx),
    );
    expect(
      tester.getTopLeft(tabBtn).dx,
      greaterThan(tester.getTopLeft(aiBtn).dx),
    );
  });

  testWidgets('SongEditorScreen shows working toolbar horizontal scroll arrows on desktop only when overflowing', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    // Split desktop (1100px wide): editor pane is ~611px wide -> toolbar overflows horizontally.
    tester.view.physicalSize = const Size(1100, 840);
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

    final leftBtn = find.byKey(
      const ValueKey<String>('editor_toolbar_scroll_left_btn'),
    );
    final rightBtn = find.byKey(
      const ValueKey<String>('editor_toolbar_scroll_right_btn'),
    );
    expect(leftBtn, findsOneWidget);
    expect(rightBtn, findsOneWidget);

    final scrollView = tester.widget<SingleChildScrollView>(
      find.byKey(const ValueKey<String>('editor_toolbar_scroll')),
    );
    final ctrl = scrollView.controller!;
    expect(ctrl.offset, 0);

    // Click right scroll arrow -> scrolls horizontally to the right.
    await tester.tap(rightBtn);
    await tester.pumpAndSettle();
    expect(ctrl.offset, greaterThan(100));

    // Click left scroll arrow -> scrolls back left to 0.
    await tester.tap(leftBtn);
    await tester.pumpAndSettle();
    expect(ctrl.offset, 0);
  });

  testWidgets('SongEditorScreen hides/shows desktop preview pane and omits Propose to catalog from topbar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);
    await userStore.upsertCustomSong(
      CustomSong(
        id: 'existing-1',
        title: 'Campfire Song',
        artist: 'Me',
        content: '[C]Hello world',
        updateTimeMs: 1000,
      ),
    );
    final router = createAppRouter(initialLocation: '/editor/existing-1');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          userDataStoreProvider.overrideWithValue(userStore),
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

    // Propose to catalog icon button is removed from the editor topbar.
    expect(find.byTooltip('Propose to catalog'), findsNothing);

    // Desktop split preview is visible by default.
    expect(find.widgetWithText(ChoiceChip, 'Chords above'), findsOneWidget);
    expect(find.byTooltip('Hide preview'), findsNWidgets(2));

    // Toggle preview off via AppBar button -> preview disappears.
    await tester.tap(
      find.byKey(const ValueKey<String>('editor_toggle_preview_btn')),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Chords above'), findsNothing);
    expect(find.byTooltip('Show preview'), findsOneWidget);

    // Toggle preview back on -> preview reappears.
    await tester.tap(
      find.byKey(const ValueKey<String>('editor_toggle_preview_btn')),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Chords above'), findsOneWidget);

    // Hide preview via close button in preview header -> persisted in AppSettings!
    await tester.tap(
      find.byKey(const ValueKey<String>('editor_hide_preview_pane_btn')),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Chords above'), findsNothing);
    expect((await userStore.getSettings()).editorShowPreview, isFalse);

    // Reopening editor remembers the hidden-preview preference.
    router.go('/editor/new');
    await tester.pumpAndSettle();
    router.go('/editor/existing-1');
    await tester.pumpAndSettle();
    expect(find.text('Song Editor'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Chords above'), findsNothing);
    expect(find.byTooltip('Show preview'), findsOneWidget);
  });

  testWidgets('SongEditorScreen shows live chords-above warning with one-tap Fix that moves chords inline', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 844);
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

    final lyricsFinder = find.byType(TextField);
    final ctrl = tester.widget<TextField>(lyricsFinder).controller!;

    await tester.enterText(
      lyricsFinder,
      'G        Em\nEvery breath you take\nC        D\nEvery move you make',
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Chords appear to be on separate lines above the lyrics'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(TextButton, 'Fix'));
    await tester.pumpAndSettle();

    expect(ctrl.text, contains('[G]Every'));
    expect(ctrl.text, contains('[Em]'));
    expect(ctrl.text, contains('[C]Every'));
    expect(
      find.textContaining('Chords appear to be on separate lines above the lyrics'),
      findsNothing,
    );
  });

  test('extractUniqueChords extracts unique whole bracketed chord sections', () {
    const lyrics = '''
[Am]Hello [Am F]world [Am  F]again
[F Am]Switch [Chorus] []
{section:tab}
e|---[E G]---|
{/section}
[C]End [Am F]line
''';
    expect(
      LyricsEditorUtils.extractUniqueChords(lyrics, ChordsNotation.english),
      equals(['Am', 'Am F', 'F Am', 'C']),
    );
  });

  testWidgets('AdminArtistPicker supports reordering primary and secondary artists', (
    tester,
  ) async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    var selected = const [
      Artist(id: 'a-1', name: 'Zulu Singer'),
      Artist(id: 'a-2', name: 'Alpha Band'),
      Artist(id: 'a-3', name: 'Middle Guest'),
    ];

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
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => AdminArtistPicker(
                selectedArtists: selected,
                onChanged: (next) => setState(() => selected = next),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1. '), findsOneWidget);
    expect(find.text('2. '), findsOneWidget);
    expect(find.text('3. '), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('admin_artist_move_left_1')),
    );
    await tester.pumpAndSettle();
    expect(
      selected.map((a) => a.name).toList(),
      equals(['Alpha Band', 'Zulu Singer', 'Middle Guest']),
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('admin_artist_move_right_1')),
    );
    await tester.pumpAndSettle();
    expect(
      selected.map((a) => a.name).toList(),
      equals(['Alpha Band', 'Middle Guest', 'Zulu Singer']),
    );
  });
}
