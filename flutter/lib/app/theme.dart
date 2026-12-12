import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models/enums.dart';

const Color songbookSeedColor = Color(0xFF1564C0);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.dark;

  void setThemeMode(ThemeMode mode) => state = mode;

  void syncFromPreference(ColorSchemePreference pref) {
    state = switch (pref) {
      ColorSchemePreference.dark => ThemeMode.dark,
      ColorSchemePreference.bright => ThemeMode.light,
      ColorSchemePreference.system => ThemeMode.system,
    };
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

ThemeData buildSongbookTheme(Brightness brightness) {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: songbookSeedColor,
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    fontFamily: 'Roboto',
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: colorScheme.surfaceContainer,
      foregroundColor: colorScheme.onSurface,
      elevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      backgroundColor: colorScheme.surfaceContainer,
    ),
  );
}
