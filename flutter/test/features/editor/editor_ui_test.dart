import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
import 'package:songbook/features/admin/admin_service.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';

class _RecordingUrlBridge extends NoopPlatformBridge {
  final List<String> openedUrls = <String>[];

  @override
  Future<bool> openExternalUrl(String url) async {
    openedUrls.add(url);
    return true;
  }
}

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

Future<SongbookDatabase> _pumpEditorApp(
  WidgetTester tester, {
  String initialLocation = AppRoutes.customSongs,
  Size size = const Size(420, 844),
  bool isAdmin = false,
  PlatformBridge? platformBridge,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final db = SongbookDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalogStore = DriftCatalogStore(db);
  final router = createAppRouter(initialLocation: initialLocation);
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        songbookDatabaseProvider.overrideWithValue(db),
        secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
        catalogSeedLoaderProvider.overrideWithValue(
          _NoopSeedLoader(catalogStore),
        ),
        if (isAdmin)
          adminAuthProvider.overrideWith(_SignedInAdminAuthNotifier.new),
        if (platformBridge != null)
          platformBridgeProvider.overrideWithValue(platformBridge),
        appRouterProvider.overrideWithValue(router),
      ],
      child: const SongbookApp(),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

void main() {
  testWidgets(
    'My Songs file-manager creates folders, creates/edits songs with chord tools, and tracks version history',
    (tester) async {
      final db = await _pumpEditorApp(tester);

      // 1. CrossTrack bar opens Google Drive-based CrossTrack sheet (no 24h guest sync).
      expect(find.textContaining('CrossTrack'), findsOneWidget);
      await tester.tap(find.textContaining('CrossTrack'));
      await tester.pumpAndSettle();
      expect(find.text('Google Drive Sync'), findsOneWidget);
      expect(find.text('Connect Google Drive in Settings'), findsOneWidget);
      expect(find.text('Quick 24h Guest Sync (Code)'), findsNothing);
      expect(find.text('Start 24h guest session'), findsNothing);
      Navigator.of(
        tester.element(find.text('Connect Google Drive in Settings')),
      ).pop();
      await tester.pumpAndSettle();

      // 2. Create a folder in file-manager My Songs view and drill into it.
      await tester.tap(find.text('New folder'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Campfire');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Campfire'), findsOneWidget);
      await tester.tap(find.text('Campfire'));
      await tester.pumpAndSettle();
      expect(find.textContaining('This folder is empty'), findsOneWidget);

      // 3. Create a new song inside Campfire folder via Editor.
      await tester.tap(find.text('New song'));
      await tester.pumpAndSettle();
      expect(find.text('New Song'), findsOneWidget);

      // Title and Artist fields are hidden until pressing Edit metadata on the metadata bar.
      expect(find.widgetWithText(TextField, 'Title'), findsNothing);
      expect(find.widgetWithText(TextField, 'Artist'), findsNothing);

      await tester.tap(find.text('Edit metadata'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Title'),
        'My Ballad',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Artist'),
        'Me',
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('My Ballad - Me · Folder: Campfire'), findsOneWidget);

      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.contains("Oh can't you [C]see") ?? false),
        ),
        'G        Em\nEvery breath you take',
      );
      await tester.pumpAndSettle();

      // Run Detect & Inline quick tool!
      final detectInlineBtn = find.text('Detect & Inline');
      await tester.ensureVisible(detectInlineBtn);
      await tester.pumpAndSettle();
      await tester.tap(detectInlineBtn);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('[G]Every bre[Em]ath you take'),
        findsOneWidget,
      );

      // Open Tools sheet & verify all tools are accessible.
      await tester.ensureVisible(find.text('Tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();
      expect(find.text('Chord Editor Tools'), findsOneWidget);
      await tester.ensureVisible(find.text('Align misplaced mid-word chords'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Align misplaced mid-word chords'));
      await tester.pumpAndSettle();

      // AI Composer is available for regular (non-admin) users too.
      expect(find.text('AI Composer'), findsOneWidget);

      // Save the new song.
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Song is now listed inside Campfire folder!
      expect(find.text('My Ballad'), findsOneWidget);

      // 4. Edit song again to verify automatic rolling local version history.
      await tester.tap(find.byTooltip('Edit song'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.contains("Oh can't you [C]see") ?? false),
        ),
        '[G]Updated lyrics version two',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final userStore = DriftUserDataStore(db);
      final savedSongs = await userStore.getCustomSongs();
      expect(savedSongs.length, 1);
      expect(savedSongs.single.folder, 'Campfire');
      expect(savedSongs.single.versionHistory.length, 1);
      expect(savedSongs.single.content, '[G]Updated lyrics version two');
    },
  );

  testWidgets('Editor Tutorial screen renders Every Breath You Take guide and live preview', (
    tester,
  ) async {
    await _pumpEditorApp(tester, initialLocation: AppRoutes.editorTutorial);

    expect(find.text('Chord Format Guide'), findsOneWidget);
    expect(find.textContaining('Every Breath You Take'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('tutorial_avoid_card')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('tutorial_recommended_card')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('tutorial_avoid_code')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('tutorial_recommended_code')),
      findsOneWidget,
    );
    expect(find.textContaining('{section:tab}'), findsNothing);
    expect(find.textContaining('guitar tabs'), findsNothing);
    final inlineChip = find.widgetWithText(ChoiceChip, 'Inline');
    await tester.scrollUntilVisible(
      inlineChip,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(inlineChip);
    await tester.pumpAndSettle();
    await tester.tap(inlineChip);
    await tester.pumpAndSettle();

    // Direct open shows Back/Home button and Copy example works without overflow on 360px phone.
    expect(find.byTooltip('Back to Songbook'), findsOneWidget);
    final copyBtn = find.text('Copy example');
    await tester.scrollUntilVisible(
      copyBtn,
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(copyBtn);
    await tester.pumpAndSettle();
    await tester.tap(copyBtn);
    await tester.pumpAndSettle();
    expect(find.text('Example copied to clipboard'), findsOneWidget);

    // Full specification link card points to https://igrek51.github.io/songbook/chord-format/.
    final docsLinkCard = find.byKey(
      const ValueKey<String>('tutorial_docs_link_card'),
    );
    await tester.scrollUntilVisible(
      docsLinkCard,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(docsLinkCard);
    await tester.pumpAndSettle();
    expect(
      find.text('https://igrek51.github.io/songbook/chord-format/'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Song Editor metadata sheet (+ New folder), chord insert strip, cursor preservation, validation jump, preview pane, and AI helper',
    (tester) async {
      final urlBridge = _RecordingUrlBridge();
      await _pumpEditorApp(
        tester,
        initialLocation: '${AppRoutes.editor}/new',
        size: const Size(1100, 840),
        platformBridge: urlBridge,
      );

      // Direct open has Home fallback button.
      expect(find.byTooltip('Back to My Songs'), findsOneWidget);

      // Desktop split preview shows empty placeholder initially.
      expect(
        find.text(
          'Live preview will appear here as you type lyrics and [chords]',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(ChoiceChip, 'Chords above'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Inline'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Lyrics only'), findsOneWidget);

      // Title and Artist fields are hidden in main view; tapping metadata bar opens sheet.
      expect(find.widgetWithText(TextField, 'Title'), findsNothing);
      expect(find.widgetWithText(TextField, 'Artist'), findsNothing);
      expect(
        find.text('Add title, artist, key, capo, tempo...'),
        findsOneWidget,
      );
      await tester.tap(find.text('Edit metadata'));
      await tester.pumpAndSettle();

      // Verify Title, Artist, Key, and Capo inputs are present in metadata sheet.
      expect(find.widgetWithText(TextField, 'Title'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Artist'), findsOneWidget);
      expect(find.text('Key'), findsOneWidget);
      expect(find.text('Capo'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Tempo (BPM)'),
        '120',
      );
      await tester.enterText(find.widgetWithText(TextField, 'Metre'), '4/4');

      // Create a new folder inline from the Folder dropdown.
      await tester.tap(find.text('Unfiled'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ New folder').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Folder name'),
        'Acoustic',
      );
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(
        find.text('120 BPM · 4/4 · Folder: Acoustic'),
        findsOneWidget,
      );

      // Enter lyrics with chords -> quick insert strip shows [Am] and [G].
      final lyricsFinder = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.hintText?.contains("Oh can't you [C]see") ?? false),
      );
      await tester.enterText(
        lyricsFinder,
        '[Am]Line one\n[G]Line two with mi[C]dword',
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ActionChip, '[Am]'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '[G]'), findsOneWidget);

      // Place cursor near start of line 1 and run Align misplaced mid-word chords -> cursor stays near line 1.
      final lyricsField = tester.widget<TextField>(lyricsFinder);
      final ctrl = lyricsField.controller!;
      ctrl.selection = const TextSelection.collapsed(offset: 4);
      await tester.pump();

      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Align misplaced mid-word chords'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Align misplaced mid-word chords'));
      await tester.pumpAndSettle();
      expect(ctrl.text, contains('[C]midword'));
      expect(ctrl.selection.baseOffset, lessThan(12));

      // Tap [Am] quick chord chip -> inserts [Am] at cursor.
      final beforeInsert = ctrl.text;
      await tester.tap(find.widgetWithText(ActionChip, '[Am]'));
      await tester.pumpAndSettle();
      expect(ctrl.text.length, beforeInsert.length + 4);

      // Ctrl+Z undoes insertion, Ctrl+Y redoes it.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(ctrl.text, beforeInsert);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(ctrl.text.length, beforeInsert.length + 4);

      // Validation banner shows 1-based line number for unclosed bracket and jumps cursor on tap.
      await tester.enterText(lyricsFinder, '[Am]Good line\n[G broken bracket');
      await tester.pumpAndSettle();
      expect(find.textContaining('Line 2: Missing closing "]"'), findsOneWidget);
      ctrl.selection = const TextSelection.collapsed(offset: 0);
      await tester.tap(find.textContaining('Line 2: Missing closing "]"'));
      await tester.pumpAndSettle();
      expect(ctrl.selection.baseOffset, '[Am]Good line\n'.length);

      // AI Composer sheet: opens on Edit tab when draft lyrics exist, has no BYOK Gemini tab,
      // supports preset chips, and provides ChatGPT / Gemini / Claude new-chat buttons.
      await tester.ensureVisible(find.text('AI Composer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI Composer'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('AI Composer'),
        ),
        findsOneWidget,
      );
      expect(find.text('Compose'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Gemini API (BYOK)'), findsNothing);
      expect(find.text('Get a free key at aistudio.google.com'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Paste'),
        ),
        findsOneWidget,
      );
      expect(find.text('ChatGPT'), findsOneWidget);
      expect(find.text('Gemini'), findsOneWidget);
      expect(find.text('Claude'), findsOneWidget);

      final applyBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Apply & validate'),
      );
      expect(applyBtn.onPressed, isNull);

      // Edit tab validates missing instruction before copying prompt.
      await tester.tap(find.text('Copy prompt'));
      await tester.pumpAndSettle();
      expect(
        find.text('Describe the change or pick a preset first.'),
        findsOneWidget,
      );

      // Preset chip populates the custom instruction field.
      await tester.tap(find.text('Fix Polish diacritics'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Polish diacritical marks'), findsOneWidget);
      await tester.tap(find.text('Copy prompt'));
      await tester.pumpAndSettle();
      expect(find.text('Prompt copied to clipboard.'), findsOneWidget);
      for (final target in const [
        ('ChatGPT', 'https://chatgpt.com/'),
        ('Gemini', 'https://gemini.google.com/'),
        ('Claude', 'https://claude.ai/new'),
      ]) {
        await tester.tap(find.text(target.$1));
        await tester.pumpAndSettle();
        expect(urlBridge.openedUrls, contains(target.$2));
      }
      Navigator.of(
        tester.element(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('AI Composer'),
          ),
        ),
      ).pop();
      await tester.pumpAndSettle();

      // Clear editor lyrics -> AI Composer opens on Compose tab, validates missing
      // title/lyrics, and applies sanitized lyrics + fills empty Title/Artist metadata.
      await tester.enterText(lyricsFinder, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('AI Composer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI Composer'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Copy prompt'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a song title or some lyrics first.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Song title'),
        'Every Breath You Take',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Artist'),
        'The Police',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Paste AI result here'),
        '[Verse 1]\nOh can\'t you [C]see, you belong to [G]me',
      );
      await tester.pumpAndSettle();
      final applyComposerBtn = find.widgetWithText(
        FilledButton,
        'Apply & validate',
      );
      await tester.ensureVisible(applyComposerBtn);
      await tester.pumpAndSettle();
      await tester.tap(applyComposerBtn);
      await tester.pumpAndSettle();

      expect(ctrl.text, "Oh can't you [C]see, you belong to [G]me");
      expect(find.textContaining('Every Breath You Take'), findsWidgets);
      expect(find.textContaining('The Police'), findsWidgets);
    },
  );

  testWidgets(
    'My Songs confirms single delete, filters inline, moves multi-select to folder, shows sort checkmarks and open-folder menu',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final userStore = DriftUserDataStore(db);
      await userStore.upsertCustomSong(
        CustomSong(
          id: 's-1',
          title: 'Campfire Blues',
          artist: 'Alice',
          content: '[Am]Singing by the fire',
          updateTimeMs: 1000,
        ),
      );
      await userStore.upsertCustomSong(
        CustomSong(
          id: 's-2',
          title: 'Starlight Waltz',
          artist: 'Bob',
          content: '[C]Dancing under stars',
          updateTimeMs: 2000,
        ),
      );
      final catalogStore = DriftCatalogStore(db);
      final router = createAppRouter(initialLocation: AppRoutes.customSongs);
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

      // 1. Sort menu shows active checkmark.
      await tester.tap(find.byTooltip('Sort songs'));
      await tester.pumpAndSettle();
      final titleItem = tester.widget<CheckedPopupMenuItem<CustomSongsOrdering>>(
        find.widgetWithText(
          CheckedPopupMenuItem<CustomSongsOrdering>,
          'Sort by title',
        ),
      );
      expect(titleItem.checked, isTrue);
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<CustomSongsOrdering>,
          'Sort by artist',
        ),
      );
      await tester.pumpAndSettle();

      // 2. Inline filter searches by lyrics/title.
      await tester.tap(find.byTooltip('Filter songs'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'fire');
      await tester.pumpAndSettle();
      expect(find.text('Campfire Blues'), findsOneWidget);
      expect(find.text('Starlight Waltz'), findsNothing);
      await tester.tap(find.byTooltip('Close filter'));
      await tester.pumpAndSettle();
      expect(find.text('Starlight Waltz'), findsOneWidget);

      // 3. Multi-select Move to folder (+ New folder) and open-folder menu.
      await tester.longPress(find.text('Campfire Blues'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Starlight Waltz'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Move selected to folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ New folder'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Folder name'),
        'Setlist',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Setlist'), findsOneWidget);
      await tester.tap(find.text('Setlist'));
      await tester.pumpAndSettle();
      expect(find.text('Campfire Blues'), findsOneWidget);

      // Open-folder menu has Rename, Export ZIP, Delete folder.
      await tester.tap(find.byTooltip('Folder options'));
      await tester.pumpAndSettle();
      expect(find.text('Rename folder'), findsOneWidget);
      expect(find.text('Export folder as ZIP'), findsOneWidget);
      expect(find.text('Delete folder'), findsOneWidget);
      Navigator.of(tester.element(find.text('Rename folder'))).pop();
      await tester.pumpAndSettle();

      // 4. Single-song menu includes Manage playlists + My Songs extras, and delete shows confirmation dialog first.
      expect(find.byTooltip('Edit song'), findsWidgets);
      await tester.tap(find.byTooltip('Song options').first);
      await tester.pumpAndSettle();
      expect(find.text('Manage playlists'), findsOneWidget);
      expect(find.text('Edit song'), findsOneWidget);
      expect(find.text('Share link'), findsOneWidget);
      expect(find.text('Song info'), findsOneWidget);
      expect(find.textContaining('Version history'), findsOneWidget);
      expect(find.text('Move to folder'), findsOneWidget);
      expect(find.text('Propose to catalog'), findsOneWidget);
      expect(find.text('Export as .txt file'), findsOneWidget);
      expect(find.text('Copy as .txt (with metadata)'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete "Campfire Blues"?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Campfire Blues'), findsOneWidget);

      await tester.tap(find.byTooltip('Song options').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Campfire Blues'), findsNothing);
    },
  );

  testWidgets(
    'editor draft autosave is disabled by default and recovers drafts when enabled without overwriting saved song',
    (tester) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final kv = InMemorySecureKvStore();

      await userStore.upsertCustomSong(
        CustomSong(
          id: 'song-draft-1',
          title: 'Original Title',
          artist: 'Artist A',
          content: '[C]Saved lyrics',
          updateTimeMs: 1000,
        ),
      );

      Future<void> pumpEditor(GoRouter router) async {
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              songbookDatabaseProvider.overrideWithValue(db),
              catalogStoreProvider.overrideWithValue(catalogStore),
              userDataStoreProvider.overrideWithValue(userStore),
              secureKvStoreProvider.overrideWithValue(kv),
              catalogSeedLoaderProvider.overrideWithValue(
                _NoopSeedLoader(catalogStore),
              ),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();
      }

      // 1. Disabled by default: editing and waiting past debounce writes nothing.
      final router1 = createAppRouter(initialLocation: '/editor/song-draft-1');
      addTearDown(router1.dispose);
      await pumpEditor(router1);

      final lyricsField = find.widgetWithText(TextField, '[C]Saved lyrics');
      expect(lyricsField, findsOneWidget);
      await tester.enterText(lyricsField, '[G]Experimental edit');
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(
        await kv.read('songbook.editor_draft_v1:song:song-draft-1'),
        isNull,
      );

      // 2. Enable autosave: editing saves draft separately from Drift DB.
      await userStore.saveSettings(
        AppSettings(editorAutosaveDrafts: true),
      );
      final router2 = createAppRouter(initialLocation: '/editor/song-draft-1');
      addTearDown(router2.dispose);
      await pumpEditor(router2);

      await tester.enterText(
        find.widgetWithText(TextField, '[C]Saved lyrics'),
        '[G]Recovered line',
      );
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();

      expect(
        await kv.read('songbook.editor_draft_v1:song:song-draft-1'),
        contains('[G]Recovered line'),
      );
      // Saved song in Drift is untouched until explicit Save.
      expect(
        (await userStore.getCustomSongs()).single.content,
        '[C]Saved lyrics',
      );

      // 3. Reopen editor -> recovery banner appears; Restore loads draft without saving.
      final router3 = createAppRouter(initialLocation: '/editor/song-draft-1');
      addTearDown(router3.dispose);
      await pumpEditor(router3);

      expect(
        find.byKey(const ValueKey<String>('editor_draft_recovery_banner')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('editor_draft_restore_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('[G]Recovered line'), findsOneWidget);
      expect(
        (await userStore.getCustomSongs()).single.content,
        '[C]Saved lyrics',
      );

      // 4. Explicit Save persists changes and removes stored draft.
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        (await userStore.getCustomSongs()).single.content,
        '[G]Recovered line',
      );
      expect(
        await kv.read('songbook.editor_draft_v1:song:song-draft-1'),
        isNull,
      );
    },
  );
}
