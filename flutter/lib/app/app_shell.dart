import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models/models.dart';
import '../features/account/account_service.dart';
import '../features/admin/admin_service.dart';
import '../features/cast/cast_controller.dart';
import '../features/catalog/library_controller.dart';
import '../features/catalog/song_actions.dart';
import '../l10n/app_strings.dart';
import '../platform/web_storage_persistence.dart';
import 'keyboard_shortcuts_dialog.dart';
import 'router.dart';

const double kWideLayoutBreakpoint = 720;

class _PrimaryTab {
  const _PrimaryTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const List<_PrimaryTab> _primaryTabs = [
  _PrimaryTab(
    label: 'Top',
    icon: Icons.trending_up_outlined,
    selectedIcon: Icons.trending_up,
  ),
  _PrimaryTab(
    label: 'Search',
    icon: Icons.search_outlined,
    selectedIcon: Icons.search,
  ),
  _PrimaryTab(
    label: 'Artists',
    icon: Icons.people_outline,
    selectedIcon: Icons.people,
  ),
  _PrimaryTab(
    label: 'Latest',
    icon: Icons.new_releases_outlined,
    selectedIcon: Icons.new_releases,
  ),
  _PrimaryTab(
    label: 'My Songs',
    icon: Icons.library_music_outlined,
    selectedIcon: Icons.library_music,
  ),
];

class _DrawerEntry {
  const _DrawerEntry({
    required this.label,
    required this.icon,
    required this.route,
  });

  final String label;
  final IconData icon;
  final String route;
}

const List<_DrawerEntry> _libraryEntries = [
  _DrawerEntry(
    label: 'Playlists',
    icon: Icons.queue_music_outlined,
    route: AppRoutes.playlists,
  ),
  _DrawerEntry(
    label: 'Favourites',
    icon: Icons.star_outline,
    route: AppRoutes.favourites,
  ),
  _DrawerEntry(
    label: 'History',
    icon: Icons.history,
    route: AppRoutes.history,
  ),
];

const List<_DrawerEntry> _toolEntries = [
  _DrawerEntry(
    label: 'SongCast',
    icon: Icons.cast_outlined,
    route: AppRoutes.cast,
  ),
  _DrawerEntry(
    label: 'Chord Diagrams',
    icon: Icons.grid_view_outlined,
    route: AppRoutes.chordDiagrams,
  ),
  _DrawerEntry(
    label: 'Feedback',
    icon: Icons.forum_outlined,
    route: AppRoutes.feedback,
  ),
  _DrawerEntry(
    label: 'Settings',
    icon: Icons.settings_outlined,
    route: AppRoutes.settings,
  ),
];

const _DrawerEntry _adminDrawerEntry = _DrawerEntry(
  label: 'Admin',
  icon: Icons.admin_panel_settings_outlined,
  route: AppRoutes.admin,
);

class SongbookAppShell extends ConsumerStatefulWidget {
  const SongbookAppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<SongbookAppShell> createState() => _SongbookAppShellState();
}

class _SongbookAppShellState extends ConsumerState<SongbookAppShell> {
  bool _appliedHomeScreen = false;
  bool _showNonPersistentBanner = false;

  StatefulNavigationShell get navigationShell => widget.navigationShell;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      unawaited(_checkWebStoragePersistence());
    }
  }

  Future<void> _checkWebStoragePersistence() async {
    final persistent = await isStoragePersistent();
    if (!persistent && mounted) {
      setState(() => _showNonPersistentBanner = true);
    }
  }

  void _maybeApplyHomeScreen(LibraryState library) {
    if (_appliedHomeScreen || library.isLoading) return;
    _appliedHomeScreen = true;
    final pref = library.settings.homeScreen;
    if (pref == HomeScreenPreference.topSongs ||
        navigationShell.currentIndex != 0) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (pref) {
        case HomeScreenPreference.topSongs:
          break;
        case HomeScreenPreference.songSearch:
          _onSelectTab(1);
        case HomeScreenPreference.songTree:
          _onSelectTab(2);
        case HomeScreenPreference.latestSongs:
          _onSelectTab(3);
        case HomeScreenPreference.customSongs:
          _onSelectTab(4);
        case HomeScreenPreference.playlists:
          unawaited(context.push(AppRoutes.playlists));
        case HomeScreenPreference.favourites:
          unawaited(context.push(AppRoutes.favourites));
        case HomeScreenPreference.history:
          unawaited(context.push(AppRoutes.history));
        case HomeScreenPreference.lastSong:
          if (library.history.isNotEmpty) {
            unawaited(
              context.push(songPreviewPath(library.history.first.songRef)),
            );
          }
      }
    });
  }

  void _onSelectTab(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  bool _isTypingInTextField() {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _handleShellKey(
    BuildContext context,
    WidgetRef ref,
    KeyEvent event,
  ) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_isTypingInTextField()) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final altPressed = HardwareKeyboard.instance.isAltPressed;

    // `?` (or Shift + `/`) opens the keyboard shortcuts cheatsheet.
    if (key == LogicalKeyboardKey.question ||
        (key == LogicalKeyboardKey.slash &&
            HardwareKeyboard.instance.isShiftPressed)) {
      unawaited(showKeyboardShortcutsDialog(context));
      return KeyEventResult.handled;
    }

    // `/` jumps straight to the Search tab (index 1).
    if (key == LogicalKeyboardKey.slash) {
      _onSelectTab(1);
      return KeyEventResult.handled;
    }

    // `R` opens a random song when not editing text.
    if (key == LogicalKeyboardKey.keyR &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isMetaPressed &&
        !altPressed) {
      unawaited(openRandomSong(context, ref));
      return KeyEventResult.handled;
    }

    // Alt+1..5 switches between primary tabs on Desktop/Web.
    if (altPressed) {
      final tabIndex = switch (key) {
        LogicalKeyboardKey.digit1 => 0,
        LogicalKeyboardKey.digit2 => 1,
        LogicalKeyboardKey.digit3 => 2,
        LogicalKeyboardKey.digit4 => 3,
        LogicalKeyboardKey.digit5 => 4,
        _ => null,
      };
      if (tabIndex != null) {
        _onSelectTab(tabIndex);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  String _tabLabel(AppStrings s, int index) {
    return switch (index) {
      0 => s.tabTop,
      1 => s.tabSearch,
      2 => s.tabArtists,
      3 => s.tabLatest,
      4 => s.tabMySongs,
      _ => _primaryTabs[index].label,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    _maybeApplyHomeScreen(library);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= kWideLayoutBreakpoint;
    final currentTabLabel = _tabLabel(s, navigationShell.currentIndex);
    final showLangFilter =
        navigationShell.currentIndex == 0 || navigationShell.currentIndex == 2;
    final excludedCount = library.excludedLanguages.length;
    final cast = ref.watch(castControllerProvider);
    final colorScheme = Theme.of(context).colorScheme;

    final liveCastBanner = cast.isInRoom
        ? Material(
            color: colorScheme.primaryContainer,
            child: InkWell(
              onTap: () => unawaited(context.push(AppRoutes.cast)),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.cast_connected,
                      size: 16,
                      color: colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'SongCast #${cast.shortId} · ${cast.isPresenter ? s.liveCastPresenting : s.liveCastSpectating}',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      s.openLabel,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ],
                ),
              ),
            ),
          )
        : null;

    final storageWarningBanner = _showNonPersistentBanner
        ? Material(
            color: colorScheme.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_off_outlined,
                    size: 16,
                    color: colorScheme.onTertiaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.nonPersistentStorageWarning,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _showNonPersistentBanner = false);
                      unawaited(context.push(AppRoutes.settings));
                    },
                    child: Text(s.backupLabel),
                  ),
                  IconButton(
                    tooltip: s.dismissLabel,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () =>
                        setState(() => _showNonPersistentBanner = false),
                  ),
                ],
              ),
            ),
          )
        : null;

    final mainContent = Column(
      children: [
        ?liveCastBanner,
        ?storageWarningBanner,
        Expanded(child: navigationShell),
      ],
    );

    return PopScope(
      canPop: navigationShell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && navigationShell.currentIndex != 0) {
          _onSelectTab(0);
        }
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) => _handleShellKey(context, ref, event),
        child: FocusTraversalGroup(
          child: Scaffold(
            appBar: AppBar(
              title: Text('${s.appTitle} · $currentTabLabel'),
              actions: [
                if (showLangFilter)
                  IconButton(
                    tooltip: s.tooltipFilterLanguages,
                    icon: Badge(
                      isLabelVisible: excludedCount > 0,
                      label: Text('$excludedCount'),
                      child: const Icon(Icons.filter_list),
                    ),
                    onPressed: () =>
                        unawaited(showLanguageFilterSheet(context, ref)),
                  ),
                IconButton(
                  tooltip: s.tooltipRandomSong,
                  icon: const Icon(Icons.shuffle),
                  onPressed: () => unawaited(openRandomSong(context, ref)),
                ),
              ],
            ),
            drawer: const SongbookDrawer(),
            body: isWide
                ? Row(
                    children: [
                      NavigationRail(
                        selectedIndex: navigationShell.currentIndex,
                        onDestinationSelected: _onSelectTab,
                        labelType: NavigationRailLabelType.all,
                        destinations: [
                          for (var i = 0; i < _primaryTabs.length; i++)
                            NavigationRailDestination(
                              icon: Icon(_primaryTabs[i].icon),
                              selectedIcon: Icon(_primaryTabs[i].selectedIcon),
                              label: Text(_tabLabel(s, i)),
                            ),
                        ],
                      ),
                      const VerticalDivider(width: 1, thickness: 1),
                      Expanded(child: mainContent),
                    ],
                  )
                : mainContent,
            bottomNavigationBar: isWide
                ? null
                : NavigationBar(
                    selectedIndex: navigationShell.currentIndex,
                    onDestinationSelected: _onSelectTab,
                    destinations: [
                      for (var i = 0; i < _primaryTabs.length; i++)
                        NavigationDestination(
                          icon: Icon(_primaryTabs[i].icon),
                          selectedIcon: Icon(_primaryTabs[i].selectedIcon),
                          label: _tabLabel(s, i),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class SongbookDrawer extends ConsumerWidget {
  const SongbookDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final location = GoRouterState.of(context).uri.path;
    final colorScheme = Theme.of(context).colorScheme;
    final unreadFeedback = ref.watch(unreadFeedbackCountProvider);
    final isAdminSignedIn = ref.watch(
      adminAuthProvider.select((s) => s.isSignedIn),
    );

    String drawerLabel(String route, String fallback) {
      return switch (route) {
        AppRoutes.playlists => s.drawerPlaylists,
        AppRoutes.favourites => s.drawerFavourites,
        AppRoutes.history => s.drawerHistory,
        AppRoutes.cast => s.drawerSongCast,
        AppRoutes.chordDiagrams => s.drawerChordDiagrams,
        AppRoutes.feedback => s.drawerFeedback,
        AppRoutes.settings => s.drawerSettings,
        AppRoutes.admin => s.drawerAdmin,
        _ => fallback,
      };
    }

    Widget buildTile(_DrawerEntry entry, {int badgeCount = 0}) {
      final selected = location == entry.route;
      return ListTile(
        leading: badgeCount > 0
            ? Badge(label: Text('$badgeCount'), child: Icon(entry.icon))
            : Icon(entry.icon),
        title: Text(drawerLabel(entry.route, entry.label)),
        selected: selected,
        onTap: () {
          Navigator.of(context).pop();
          if (!selected) {
            context.push(entry.route);
          }
        },
      );
    }

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Row(
                children: [
                  Icon(Icons.music_note, color: colorScheme.primary, size: 28),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.appTitle,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        s.appSubtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                'Library',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colorScheme.primary,
                ),
              ),
            ),
            for (final entry in _libraryEntries) buildTile(entry),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                'Tools',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colorScheme.primary,
                ),
              ),
            ),
            for (final entry in _toolEntries)
              buildTile(
                entry,
                badgeCount: entry.route == AppRoutes.feedback
                    ? unreadFeedback
                    : 0,
              ),
            if (isAdminSignedIn) buildTile(_adminDrawerEntry),
          ],
        ),
      ),
    );
  }
}
