import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'app/app.dart';
import 'core/logging/app_log_buffer.dart';
import 'features/catalog/library_controller.dart';
import 'platform/window_setup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoRouter.optionURLReflectsImperativeAPIs = true;
  AppLogBuffer.instance.log('Songbook v2 started');
  final prevOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    AppLogBuffer.instance.error(details.exceptionAsString());
    prevOnError?.call(details);
  };
  await initializeDesktopWindow();
  runApp(
    ProviderScope(
      overrides: [
        autoBackgroundSyncEnabledProvider.overrideWithValue(true),
      ],
      child: const SongbookApp(),
    ),
  );
}
