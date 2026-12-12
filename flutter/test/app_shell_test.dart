import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';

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

    final router = createAppRouter(initialLocation: initialLocation);
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appRouterProvider.overrideWithValue(router)],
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
    expect(find.text('Songbook · Top'), findsOneWidget);

    // Scroll down in Top tab.
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    final scrolledBefore = tester.state<ScrollableState>(
      find.byType(Scrollable),
    );
    expect(scrolledBefore.position.pixels, greaterThan(200));
    final savedOffset = scrolledBefore.position.pixels;

    // Switch to Search tab, then back to Top tab.
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Songbook · Search'), findsOneWidget);

    await tester.tap(find.text('Top'));
    await tester.pumpAndSettle();
    expect(find.text('Songbook · Top'), findsOneWidget);

    final scrolledAfter = tester.state<ScrollableState>(
      find.byType(Scrollable),
    );
    expect(scrolledAfter.position.pixels, closeTo(savedOffset, 1.0));
  });

  testWidgets('wide viewport uses NavigationRail instead of NavigationBar', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(1280, 800));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(find.text('Songbook · Artists'), findsOneWidget);
  });

  testWidgets('drawer navigates to Settings and switches theme mode', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Display & Theme'), findsOneWidget);

    // Default theme is dark; switch to light.
    expect(
      Theme.of(tester.element(find.text('Display & Theme'))).brightness,
      Brightness.dark,
    );

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.text('Display & Theme'))).brightness,
      Brightness.light,
    );
  });

  testWidgets('cast room deep link route renders room code', (tester) async {
    await pumpApp(tester, initialLocation: '${AppRoutes.cast}/809102');

    expect(find.textContaining('#809102'), findsOneWidget);
  });
}
