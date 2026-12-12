import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/window_setup.dart';
import 'router.dart';
import 'theme.dart';

class _ToggleWindowPresetIntent extends Intent {
  const _ToggleWindowPresetIntent();
}

class SongbookApp extends ConsumerWidget {
  const SongbookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    final pureBlack = ref.watch(pureBlackThemeProvider);

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(
          LogicalKeyboardKey.keyW,
          control: true,
          shift: true,
        ): _ToggleWindowPresetIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ToggleWindowPresetIntent: CallbackAction<_ToggleWindowPresetIntent>(
            onInvoke: (_) {
              unawaited(toggleDesktopWindowPreset());
              return null;
            },
          ),
        },
        child: MaterialApp.router(
          title: 'Songbook',
          debugShowCheckedModeBanner: false,
          theme: buildSongbookTheme(Brightness.light),
          darkTheme: buildSongbookTheme(Brightness.dark, pureBlack: pureBlack),
          themeMode: themeMode,
          routerConfig: router,
        ),
      ),
    );
  }
}
