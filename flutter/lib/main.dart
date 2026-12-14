import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'features/catalog/library_controller.dart';
import 'platform/web_storage_persistence.dart';
import 'platform/window_setup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDesktopWindow();
  unawaited(requestPersistentStorage());
  runApp(
    ProviderScope(
      overrides: [
        autoBackgroundSyncEnabledProvider.overrideWithValue(true),
      ],
      child: const SongbookApp(),
    ),
  );
}
