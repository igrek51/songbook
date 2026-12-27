import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/app_shell.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/app/theme.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/platform/client_info.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    String initialLocation = AppRoutes.top,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    await catalogStore.replaceFullCatalog(
      songs: [
        for (var i = 1; i <= 30; i++)
          Song(
            id: 'song-$i',
            legacyId: i,
            title: 'Top Song #$i',
            rank: 100.0 - i,
            artists: [Artist(id: 'art-$i', name: 'Artist $i')],
            defaultVersionId: 'ver-$i',
            versions: [
              SongVersion(
                id: 'ver-$i',
                songId: 'song-$i',
                versionNumber: 1,
                isDefault: true,
                language: i.isEven ? 'pl' : 'en',
                content: '[C]Sample song $i',
              ),
            ],
          ),
      ],
      artists: [for (var i = 1; i <= 30; i++) Artist(id: 'art-$i', name: 'Artist $i')],
      syncState: const CatalogSyncState(catalogVersion: 92, lastRevision: 1144),
    );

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
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mobile shell switches tabs and preserves Top scroll offset', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Songbook')),
      findsOneWidget,
    );

    final topListFinder = find.byKey(const PageStorageKey<String>('tab_top_list'));
    await tester.drag(topListFinder, const Offset(0, -600));
    await tester.pumpAndSettle();
    final scrolledBefore = tester.state<ScrollableState>(
      find.descendant(of: topListFinder, matching: find.byType(Scrollable)),
    );
    expect(scrolledBefore.position.pixels, greaterThan(200));
    final savedOffset = scrolledBefore.position.pixels;

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Search')),
      findsOneWidget,
    );

    await tester.tap(find.text('My Songs'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('My Songs')),
      findsOneWidget,
    );

    await tester.tap(find.text('Top'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Songbook')),
      findsOneWidget,
    );

    final scrolledAfter = tester.state<ScrollableState>(
      find.descendant(of: topListFinder, matching: find.byType(Scrollable)),
    );
    expect(scrolledAfter.position.pixels, closeTo(savedOffset, 1.0));
  });

  testWidgets('wide viewport uses NavigationRail instead of NavigationBar', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(1280, 800));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Playlists'),
      ),
      findsOneWidget,
    );
    // Secondary quick-access buttons appear in NavigationRail trailing area.
    final rail = find.byType(NavigationRail);
    expect(
      find.descendant(of: rail, matching: find.byTooltip('Latest')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.byTooltip('Artists')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.byTooltip('Favorites')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.byTooltip('SongCast')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.byTooltip('Chord Diagrams')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.byTooltip('Chromatic Tuner')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.byTooltip('Settings')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.byTooltip('Feedback')),
      findsNothing,
    );
  });

  testWidgets('drawer navigates to Settings and switches theme mode', (
    tester,
  ) async {
    await pumpApp(tester);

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
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Display'), findsOneWidget);

    await tester.tap(find.text('Display'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    final themeSegmented = tester.widget<SegmentedButton<ThemeMode>>(
      find.byKey(const ValueKey<String>('theme_segmented_button')),
    );
    expect(themeSegmented.selected, {ThemeMode.dark});
    expect(find.text('Dark Side of the Moon (Dark)'), findsOneWidget);
    expect(find.text('Whiter Shade of Pale (Light)'), findsOneWidget);

    expect(
      Theme.of(tester.element(find.text('Appearance'))).brightness,
      Brightness.dark,
    );

    // Toggle Pure Black (AMOLED) in dark mode.
    await tester.tap(find.text('Pure black (AMOLED)'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Appearance')))
          .scaffoldBackgroundColor,
      Colors.black,
    );

    await tester.tap(find.text('Whiter Shade of Pale (Light)'));
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.text('Appearance'))).brightness,
      Brightness.light,
    );
  });

  testWidgets('cast room deep link route renders room code', (tester) async {
    await pumpApp(tester, initialLocation: '${AppRoutes.cast}/809102');

    expect(find.textContaining('#809102'), findsOneWidget);
  });

  testWidgets('root path / redirects cleanly to Top Songs', (tester) async {
    await pumpApp(tester, initialLocation: '/');

    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Songbook')),
      findsOneWidget,
    );
  });

  testWidgets(
    'blue AppBar accent, drawer Browse/Library/Tools sections, Favourites shortcut, and Polish localization',
    (tester) async {
      await pumpApp(tester);

      // Verify v1-inspired blue top bar theme and lighter dark list background.
      final theme = Theme.of(
        tester.element(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Songbook'),
          ),
        ),
      );
      expect(theme.appBarTheme.backgroundColor, songbookAppBarBlue);
      expect(theme.appBarTheme.foregroundColor, Colors.white);
      expect(theme.scaffoldBackgroundColor, songbookDarkBackground);
      expect(theme.tabBarTheme.labelColor, Colors.white);
      expect(theme.tabBarTheme.unselectedLabelColor, Colors.white70);
      expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
      // Top Songs shows music note icons rather than numbered CircleAvatars.
      expect(find.byIcon(Icons.music_note_outlined), findsWidgets);
      expect(find.byType(CircleAvatar), findsNothing);

      // Verify 5 primary bottom tabs: Top, Search, My Songs, Playlists, History.
      final navBar = find.byType(NavigationBar);
      for (final label in ['Top', 'Search', 'My Songs', 'Playlists', 'History']) {
        expect(
          find.descendant(of: navBar, matching: find.text(label)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: navBar, matching: find.text('Artists')),
        findsNothing,
      );
      expect(
        find.descendant(of: navBar, matching: find.text('Latest')),
        findsNothing,
      );

      // Top bar no longer displays the global Random song shuffle button.
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.shuffle)),
        findsNothing,
      );

      // Open drawer and verify Browse / Library / Tools sections and Feedback last.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      final drawerFinder = find.byType(Drawer);
      final drawerScroll = find.descendant(
        of: drawerFinder,
        matching: find.byType(Scrollable),
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Browse')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Top')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Latest')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Artists')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Random')),
        findsOneWidget,
      );
      expect(
        tester
            .getTopLeft(
              find.descendant(of: drawerFinder, matching: find.text('Random')),
            )
            .dy,
        lessThan(
          tester
              .getTopLeft(
                find.descendant(
                  of: drawerFinder,
                  matching: find.text('Library'),
                ),
              )
              .dy,
        ),
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Library')),
        findsOneWidget,
      );

      // Tapping Random under Browse opens a random song cleanly.
      await tester.tap(
        find.descendant(of: drawerFinder, matching: find.text('Random')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Top Song #'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Re-open drawer to verify remaining sections.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      // Scroll to bottom of Tools section to verify My Proposals (end of Library),
      // Chord Diagrams grid icon, & Feedback after Settings.
      await tester.scrollUntilVisible(
        find.descendant(of: drawerFinder, matching: find.text('My Proposals')),
        200,
        scrollable: drawerScroll,
      );
      final mySongsY = tester
          .getTopLeft(
            find.descendant(of: drawerFinder, matching: find.text('My Songs')),
          )
          .dy;
      final playlistsY = tester
          .getTopLeft(
            find.descendant(of: drawerFinder, matching: find.text('Playlists')),
          )
          .dy;
      final historyY = tester
          .getTopLeft(
            find.descendant(of: drawerFinder, matching: find.text('History')),
          )
          .dy;
      final favoritesY = tester
          .getTopLeft(
            find.descendant(of: drawerFinder, matching: find.text('Favorites')),
          )
          .dy;
      final proposalsY = tester
          .getTopLeft(
            find.descendant(
              of: drawerFinder,
              matching: find.text('My Proposals'),
            ),
          )
          .dy;
      final toolsY = tester
          .getTopLeft(
            find.descendant(of: drawerFinder, matching: find.text('Tools')),
          )
          .dy;
      expect(mySongsY, lessThan(playlistsY));
      expect(playlistsY, lessThan(historyY));
      expect(historyY, lessThan(favoritesY));
      expect(favoritesY, lessThan(proposalsY));
      expect(proposalsY, lessThan(toolsY));

      await tester.scrollUntilVisible(
        find.descendant(of: drawerFinder, matching: find.text('Feedback')),
        200,
        scrollable: drawerScroll,
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.byIcon(Icons.grid_on)),
        findsOneWidget,
      );
      final settingsY = tester
          .getTopLeft(
            find.descendant(of: drawerFinder, matching: find.text('Settings')),
          )
          .dy;
      final feedbackY = tester
          .getTopLeft(
            find.descendant(of: drawerFinder, matching: find.text('Feedback')),
          )
          .dy;
      expect(feedbackY, greaterThan(settingsY));

      // Tap Favorites from Drawer -> opens Favorites on top of Playlists tab.
      await tester.scrollUntilVisible(
        find.descendant(of: drawerFinder, matching: find.text('Favorites')),
        -200,
        scrollable: drawerScroll,
      );
      await tester.tap(
        find.descendant(of: drawerFinder, matching: find.text('Favorites')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Favorites'),
        ),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Playlists'),
        ),
        findsOneWidget,
      );

      // Tap Artists from inside the drawer -> pushes ArtistsScreen with hamburger menu & person icons.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: drawerFinder, matching: find.text('Artists')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Artists'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.menu),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.arrow_back),
        ),
        findsNothing,
      );
      expect(find.byIcon(Icons.person_outline), findsWidgets);

      // Open drawer directly from Artists hamburger -> navigate to Latest -> also shows hamburger menu.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: drawerFinder, matching: find.text('Latest')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Latest'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.menu),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.arrow_back),
        ),
        findsNothing,
      );

      // Back twice returns to Playlists tab cleanly.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Switch app language to Polish in Settings and verify full PL rendering.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.descendant(of: drawerFinder, matching: find.text('Settings')),
        200,
        scrollable: drawerScroll,
      );
      await tester.tap(
        find.descendant(of: drawerFinder, matching: find.text('Settings')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Display'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('System default'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Polski').last);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Wygląd'),
        ),
        findsOneWidget,
      );
      expect(find.text('Język aplikacji'), findsOneWidget);
      expect(find.text('Czcionka tekstu'), findsOneWidget);

      // Return to main shell and verify Polish tabs + Polish drawer sections.
      await tester.tap(find.byTooltip('Wstecz'));
      await tester.pumpAndSettle();
      expect(find.text('Ustawienia'), findsOneWidget);
      await tester.tap(find.byTooltip('Wstecz'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Playlisty'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Moje'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Przeglądaj')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Biblioteka')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.descendant(of: drawerFinder, matching: find.text('Narzędzia')),
        200,
        scrollable: drawerScroll,
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Narzędzia')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.descendant(of: drawerFinder, matching: find.text('Moje Piosenki')),
        -200,
        scrollable: drawerScroll,
      );
      expect(
        find.descendant(of: drawerFinder, matching: find.text('Moje Piosenki')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'system back closes drawer on non-Top tab, switches non-Top tab to Top, and pops pushed routes cleanly without freezing',
    (tester) async {
      await pumpApp(tester);

      // Switch to Search tab, open drawer, then hit system Back -> closes drawer and stays on Search.
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Search')),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Search')),
        findsOneWidget,
      );

      // Hit system Back again on Search -> returns to Top tab cleanly.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Songbook'),
        ),
        findsOneWidget,
      );

      // Open a song -> open drawer via hamburger -> navigate to Settings -> Back twice -> responsive on Top.
      await tester.tap(find.text('Top Song #1'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.menu), findsOneWidget);

      await tester.tap(find.byIcon(Icons.menu));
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
      await tester.ensureVisible(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Display'), findsOneWidget);

      // Back from Settings -> back on Song Preview (with drawer closed & responsive).
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(find.text('Top Song #1'), findsOneWidget);

      // Back from Song Preview -> back on Top tab and still interactive.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Songbook'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('History'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'bottom NavigationBar stays above the soft keyboard on Search tab and switching tabs unfocuses keyboard',
    (tester) async {
      await pumpApp(tester, size: const Size(390, 844));
      addTearDown(tester.view.resetViewInsets);

      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      // Simulate soft keyboard occupying the bottom 300px.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();

      final navBarRect = tester.getRect(find.byType(NavigationBar));
      expect(navBarRect.bottom, closeTo(544.0, 1.0));
      expect(navBarRect.top, greaterThan(0));

      final searchField = tester.widget<TextField>(find.byType(TextField));
      expect(searchField.focusNode?.hasFocus, isTrue);

      // Tap Top tab right above the keyboard -> switches tab and unfocuses search field.
      await tester.tap(find.text('Top'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Songbook'),
        ),
        findsOneWidget,
      );
      expect(searchField.focusNode?.hasFocus, isFalse);
    },
  );

  test('AMOLED theme defines complete surface containers and TabBar/Rail/Divider themes', () {
    final amoled = buildSongbookTheme(Brightness.dark, pureBlack: true);
    expect(amoled.colorScheme.surface, Colors.black);
    expect(amoled.colorScheme.surfaceContainerHigh, const Color(0xFF181B24));
    expect(amoled.colorScheme.surfaceContainerHighest, const Color(0xFF222633));
    expect(amoled.tabBarTheme.labelColor, Colors.white);
    expect(amoled.tabBarTheme.unselectedLabelColor, Colors.white70);
    expect(amoled.tabBarTheme.indicatorColor, Colors.white);
    expect(amoled.tabBarTheme.dividerColor, Colors.transparent);
    expect(amoled.snackBarTheme.behavior, SnackBarBehavior.floating);
    expect(
      amoled.snackBarTheme.dismissDirection,
      DismissDirection.horizontal,
    );
    expect(
      amoled.navigationRailTheme.backgroundColor,
      amoled.colorScheme.surfaceContainer,
    );
    expect(amoled.dividerTheme.thickness, 1);
    expect(amoled.listTileTheme.shape, isNull);
  });

  testWidgets(
    'drawer highlights only Latest, Artists, or Favorites when active (never Top or Playlists)',
    (tester) async {
      await pumpApp(tester, size: const Size(390, 844));

      bool drawerTileSelected(String label) {
        final tileFinder = find.descendant(
          of: find.byType(Drawer),
          matching: find.ancestor(
            of: find.text(label),
            matching: find.byType(ListTile),
          ),
        );
        return tester.widget<ListTile>(tileFinder).selected;
      }

      // Open drawer -> navigate to Latest -> re-open drawer.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(drawerTileSelected('Top'), isTrue);
      await tester.tap(
        find.descendant(of: find.byType(Drawer), matching: find.text('Latest')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(drawerTileSelected('Latest'), isTrue);
      expect(drawerTileSelected('Top'), isFalse);

      // Navigate to Artists -> re-open drawer.
      await tester.tap(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Artists'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(drawerTileSelected('Artists'), isTrue);
      expect(drawerTileSelected('Top'), isFalse);
    },
  );

  testWidgets(
    'mobile shell removes duplicate bottom safe-area padding and keeps top padding cleared below AppBar',
    (tester) async {
      double? bodyTopPadding;
      double? bodyBottomPadding;
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: SongbookChromeScaffold(
              selectedTabIndex: 0,
              onSelectTab: (_) {},
              appBar: AppBar(title: const Text('Songbook')),
              body: Builder(
                builder: (context) {
                  final padding = MediaQuery.paddingOf(context);
                  bodyTopPadding = padding.top;
                  bodyBottomPadding = padding.bottom;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(bodyTopPadding, 0.0);
      expect(bodyBottomPadding, 0.0);
      final navBarRect = tester.getRect(find.byType(NavigationBar));
      expect(navBarRect.bottom, closeTo(852.0, 0.5));
      expect(find.byType(NavigationBar), findsOneWidget);
    },
  );

  testWidgets(
    'shows changelog snackbar once when opening a newer version and persists last seen version',
    (tester) async {
      final kv = InMemorySecureKvStore();
      await kv.write(kLastSeenAppVersionKvKey, '2.0.2');

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final router1 = createAppRouter(initialLocation: AppRoutes.top);
      addTearDown(router1.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            secureKvStoreProvider.overrideWithValue(kv),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            appRouterProvider.overrideWithValue(router1),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Updated to Songbook $kAppVersion'), findsOneWidget);
      expect(find.text('Changelog'), findsOneWidget);
      expect(await kv.read(kLastSeenAppVersionKvKey), kAppVersion);

      // Next launch with same saved version does not show snackbar again.
      final router2 = createAppRouter(initialLocation: AppRoutes.top);
      addTearDown(router2.dispose);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            secureKvStoreProvider.overrideWithValue(kv),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            appRouterProvider.overrideWithValue(router2),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Updated to Songbook $kAppVersion'), findsNothing);
    },
  );
}
