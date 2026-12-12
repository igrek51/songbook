import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';

import 'golden_helper.dart';

void main() {
  setUpAll(loadAppFontsForGoldens);

  Future<void> pumpShell(
    WidgetTester tester, {
    required Size size,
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

  testWidgets('golden: mobile dark shell', (tester) async {
    await pumpShell(tester, size: const Size(390, 844));
    await expectLater(
      find.byType(SongbookApp),
      matchesGoldenFile('goldens/shell_mobile_dark.png'),
    );
  });

  testWidgets('golden: desktop dark shell', (tester) async {
    await pumpShell(tester, size: const Size(1280, 800));
    await expectLater(
      find.byType(SongbookApp),
      matchesGoldenFile('goldens/shell_desktop_dark.png'),
    );
  });
}
