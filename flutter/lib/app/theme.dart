import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models/enums.dart';

const Color songbookSeedColor = Color(0xFF1564C0);
const Color songbookAppBarBlue = Color(0xFF1564C0);
const Color songbookAppBarBlueAmoled = Color(0xFF0E3D7A);
const Color songbookDarkBackground = Color(0xFF303030);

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

class PureBlackThemeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setPureBlack(bool enabled) => state = enabled;
}

final pureBlackThemeProvider =
    NotifierProvider<PureBlackThemeNotifier, bool>(PureBlackThemeNotifier.new);

ThemeData buildSongbookTheme(Brightness brightness, {bool pureBlack = false}) {
  final baseScheme = ColorScheme.fromSeed(
    seedColor: songbookSeedColor,
    brightness: brightness,
  );
  final useAmoled = brightness == Brightness.dark && pureBlack;
  final isStandardDark = brightness == Brightness.dark && !pureBlack;
  final colorScheme = useAmoled
      ? baseScheme.copyWith(
          surface: Colors.black,
          surfaceContainerLowest: Colors.black,
          surfaceContainerLow: const Color(0xFF0A0A0D),
          surfaceContainer: const Color(0xFF101218),
          surfaceContainerHigh: const Color(0xFF181B24),
          surfaceContainerHighest: const Color(0xFF222633),
        )
      : (isStandardDark
            ? baseScheme.copyWith(
                surface: songbookDarkBackground,
                surfaceContainerLowest: const Color(0xFF242424),
                surfaceContainerLow: const Color(0xFF2A2A2A),
                surfaceContainer: const Color(0xFF363636),
                surfaceContainerHigh: const Color(0xFF3E3E3E),
                surfaceContainerHighest: const Color(0xFF4A4A4A),
              )
            : baseScheme);

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: useAmoled
        ? Colors.black
        : (isStandardDark ? songbookDarkBackground : null),
    fontFamily: 'Roboto',
    // Avoid Android 16 PredictiveBackPageTransitionsBuilder gesture-lock freezes
    // with go_router + StatefulShellRoute while keeping crisp Material 3 transitions.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    // Clear focus ring for keyboard & Android TV D-pad navigation.
    focusColor: colorScheme.primary.withValues(alpha: 0.24),
    dividerTheme: DividerThemeData(
      color: useAmoled
          ? const Color(0xFF262A34)
          : (isStandardDark
                ? const Color(0xFF454545)
                : colorScheme.outlineVariant),
      thickness: 1,
      space: 1,
    ),
    listTileTheme: ListTileThemeData(
      visualDensity: VisualDensity.standard,
      minTileHeight: 58,
      minVerticalPadding: 9,
      minLeadingWidth: 24,
      horizontalTitleGap: 10,
      contentPadding: const EdgeInsets.only(left: 10, right: 4),
      titleTextStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 16,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.35,
        height: 1.25,
        color: brightness == Brightness.dark
            ? Colors.white
            : colorScheme.onSurface,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 13.5,
        letterSpacing: 0.15,
        height: 1.25,
        color: brightness == Brightness.dark
            ? const Color(0xFFD0D0D0)
            : colorScheme.onSurfaceVariant,
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      dismissDirection: DismissDirection.horizontal,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Colors.white70,
      indicatorColor: Colors.white,
      dividerColor: Colors.transparent,
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: useAmoled ? songbookAppBarBlueAmoled : songbookAppBarBlue,
      foregroundColor: Colors.white,
      iconTheme: const IconThemeData(color: Colors.white),
      actionsIconTheme: const IconThemeData(color: Colors.white),
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 2,
      elevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      backgroundColor: colorScheme.surfaceContainer,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: colorScheme.surfaceContainer,
    ),
  );
}
