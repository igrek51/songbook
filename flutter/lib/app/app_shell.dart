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
import '../features/catalog/catalog_screens.dart';
import '../features/catalog/library_controller.dart';
import '../features/catalog/playlists_screen.dart';
import '../features/catalog/song_actions.dart';
import '../features/secret/secret_commands_dialog.dart';
import '../features/settings/app_rating_sheet.dart';
import '../features/settings/backup_service.dart';
import '../l10n/app_strings.dart';
import '../platform/web_storage_persistence.dart';
import 'keyboard_shortcuts_dialog.dart';
import 'router.dart';

const double kWideLayoutBreakpoint = 720;

class _PrimaryTab {
  const _PrimaryTab({
    required this.label,
    required this.route,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final String route;
  final IconData icon;
  final IconData selectedIcon;
}

const List<_PrimaryTab> _primaryTabs = [
  _PrimaryTab(
    label: 'Top',
    route: AppRoutes.top,
    icon: Icons.trending_up_outlined,
    selectedIcon: Icons.trending_up,
  ),
  _PrimaryTab(
    label: 'Search',
    route: AppRoutes.search,
    icon: Icons.search_outlined,
    selectedIcon: Icons.search,
  ),
  _PrimaryTab(
    label: 'My Songs',
    route: AppRoutes.customSongs,
    icon: Icons.library_music_outlined,
    selectedIcon: Icons.library_music,
  ),
  _PrimaryTab(
    label: 'Playlists',
    route: AppRoutes.playlists,
    icon: Icons.queue_music_outlined,
    selectedIcon: Icons.queue_music,
  ),
  _PrimaryTab(
    label: 'History',
    route: AppRoutes.history,
    icon: Icons.history_outlined,
    selectedIcon: Icons.history,
  ),
];

/// Route path for primary bottom-bar / rail tab [index].
String primaryTabRoute(int index) => _primaryTabs[index].route;

String _primaryTabLabel(AppStrings s, int index) {
  return switch (index) {
    0 => s.tabTop,
    1 => s.tabSearch,
    2 => s.tabMySongs,
    3 => s.tabPlaylists,
    4 => s.tabHistory,
    _ => _primaryTabs[index].label,
  };
}

String? _extractPlaylistDetailId(String path) {
  const prefix = '${AppRoutes.playlists}/';
  if (!path.startsWith(prefix)) return null;
  final rest = path.substring(prefix.length);
  if (rest.isEmpty || rest.contains('/')) return null;
  return Uri.decodeComponent(rest);
}

/// Compact width for [SongbookMenuAndBackLeading] when both menu and back are shown.
const double kMenuAndBackLeadingWidth = 76.0;

/// AppBar leading widget showing the Songbook drawer menu button (with unread
/// feedback badge) and an optional back button side by side.
class SongbookMenuAndBackLeading extends ConsumerWidget {
  const SongbookMenuAndBackLeading({
    super.key,
    required this.onOpenDrawer,
    this.onBack,
  });

  final VoidCallback onOpenDrawer;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadFeedback = ref.watch(unreadFeedbackCountProvider);
    final compactStyle = IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
      minimumSize: const Size(36, 40),
    );
    final menuBtn = IconButton(
      tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
      style: onBack == null ? null : compactStyle,
      icon: Badge(
        isLabelVisible: unreadFeedback > 0,
        child: const Icon(Icons.menu),
      ),
      onPressed: onOpenDrawer,
    );
    if (onBack == null) return menuBtn;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: 4),
        menuBtn,
        IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          style: compactStyle,
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack,
        ),
      ],
    );
  }
}

/// Shared responsive Songbook navigation frame (AppBar + Drawer + mobile
/// bottom [NavigationBar] or wide [NavigationRail] with quick tool icons).
class SongbookChromeScaffold extends ConsumerStatefulWidget {
  const SongbookChromeScaffold({
    super.key,
    this.scaffoldKey,
    required this.selectedTabIndex,
    required this.onSelectTab,
    required this.appBar,
    required this.body,
    this.banners = const [],
    this.onDrawerChanged,
  });

  final GlobalKey<ScaffoldState>? scaffoldKey;
  final int selectedTabIndex;
  final ValueChanged<int> onSelectTab;
  final PreferredSizeWidget appBar;
  final Widget body;
  final List<Widget> banners;
  final DrawerCallback? onDrawerChanged;

  @override
  ConsumerState<SongbookChromeScaffold> createState() =>
      _SongbookChromeScaffoldState();
}

class _SongbookChromeScaffoldState
    extends ConsumerState<SongbookChromeScaffold> {
  final GlobalKey<ScaffoldState> _internalKey = GlobalKey<ScaffoldState>();

  GlobalKey<ScaffoldState> get _effectiveKey =>
      widget.scaffoldKey ?? _internalKey;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= kWideLayoutBreakpoint;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final compactSafeAreaNav = kIsWeb && bottomPadding > 0;

    final mobileNavBar = NavigationBar(
      height: keyboardOpen ? 60 : (compactSafeAreaNav ? 64 : null),
      selectedIndex: widget.selectedTabIndex,
      onDestinationSelected: widget.onSelectTab,
      destinations: [
        for (var i = 0; i < _primaryTabs.length; i++)
          NavigationDestination(
            icon: Icon(_primaryTabs[i].icon),
            selectedIcon: Icon(_primaryTabs[i].selectedIcon),
            label: _primaryTabLabel(s, i),
          ),
      ],
    );

    final mainContent = Column(
      children: [
        ...widget.banners,
        Expanded(
          child: Builder(
            builder: (bodyContext) => MediaQuery.removePadding(
              context: bodyContext,
              removeBottom: !isWide,
              child: widget.body,
            ),
          ),
        ),
        if (!isWide) mobileNavBar,
      ],
    );

    return Scaffold(
      key: _effectiveKey,
      onDrawerChanged: (isOpen) {
        if (isOpen) {
          FocusManager.instance.primaryFocus?.unfocus();
          if (!kIsWeb) {
            unawaited(
              SystemChannels.textInput.invokeMethod<void>('TextInput.hide'),
            );
          }
        }
        widget.onDrawerChanged?.call(isOpen);
      },
      appBar: widget.appBar,
      drawer: SongbookDrawer(
        currentTabIndex: widget.selectedTabIndex,
        onSelectTab: widget.onSelectTab,
      ),
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: widget.selectedTabIndex,
                  onDestinationSelected: widget.onSelectTab,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (var i = 0; i < _primaryTabs.length; i++)
                      NavigationRailDestination(
                        icon: Icon(_primaryTabs[i].icon),
                        selectedIcon: Icon(_primaryTabs[i].selectedIcon),
                        label: Text(_primaryTabLabel(s, i)),
                      ),
                  ],
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 8),
                            const SizedBox(
                              width: 36,
                              child: Divider(height: 1),
                            ),
                            const SizedBox(height: 6),
                            IconButton(
                              tooltip: s.tabLatest,
                              icon: const Icon(Icons.new_releases_outlined),
                              onPressed: () =>
                                  unawaited(context.push(AppRoutes.latest)),
                            ),
                            IconButton(
                              tooltip: s.tabArtists,
                              icon: const Icon(Icons.people_outline),
                              onPressed: () {
                                ref
                                    .read(selectedArtistProvider.notifier)
                                    .clear();
                                unawaited(context.push(AppRoutes.artists));
                              },
                            ),
                            IconButton(
                              tooltip: s.drawerFavourites,
                              icon: const Icon(Icons.star_outline),
                              onPressed: () {
                                widget.onSelectTab(3);
                                unawaited(context.push(AppRoutes.favourites));
                              },
                            ),
                            IconButton(
                              tooltip: s.drawerSongCast,
                              icon: const Icon(Icons.cast_outlined),
                              onPressed: () =>
                                  unawaited(context.push(AppRoutes.cast)),
                            ),
                            IconButton(
                              tooltip: s.drawerChordDiagrams,
                              icon: const Icon(Icons.grid_on),
                              onPressed: () => unawaited(
                                context.push(AppRoutes.chordDiagrams),
                              ),
                            ),
                            IconButton(
                              tooltip: s.drawerTuner,
                              icon: const Icon(Icons.graphic_eq),
                              onPressed: () =>
                                  unawaited(context.push(AppRoutes.tuner)),
                            ),
                            IconButton(
                              tooltip: s.drawerSettings,
                              icon: const Icon(Icons.settings_outlined),
                              onPressed: () =>
                                  unawaited(context.push(AppRoutes.settings)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1),
                Expanded(child: mainContent),
              ],
            )
          : mainContent,
    );
  }
}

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

const List<_DrawerEntry> _browseSecondaryEntries = [
  _DrawerEntry(
    label: 'Latest',
    icon: Icons.new_releases_outlined,
    route: AppRoutes.latest,
  ),
  _DrawerEntry(
    label: 'Artists',
    icon: Icons.people_outline,
    route: AppRoutes.artists,
  ),
];

const _DrawerEntry _favouritesDrawerEntry = _DrawerEntry(
  label: 'Favorites',
  icon: Icons.star_outline,
  route: AppRoutes.favourites,
);

const _DrawerEntry _myProposalsDrawerEntry = _DrawerEntry(
  label: 'My Proposals',
  icon: Icons.publish_outlined,
  route: AppRoutes.proposals,
);

const List<_DrawerEntry> _toolEntries = [
  _DrawerEntry(
    label: 'SongCast',
    icon: Icons.cast_outlined,
    route: AppRoutes.cast,
  ),
  _DrawerEntry(
    label: 'Chord Diagrams',
    icon: Icons.grid_on,
    route: AppRoutes.chordDiagrams,
  ),
  _DrawerEntry(
    label: 'Chromatic Tuner',
    icon: Icons.graphic_eq,
    route: AppRoutes.tuner,
  ),
  _DrawerEntry(
    label: 'Settings',
    icon: Icons.settings_outlined,
    route: AppRoutes.settings,
  ),
  _DrawerEntry(
    label: 'Feedback',
    icon: Icons.forum_outlined,
    route: AppRoutes.feedback,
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
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _appliedHomeScreen = false;
  bool _isWebStorageNonPersistent = false;
  bool _dismissedStorageBanner = false;
  bool _isDriveSignedIn = false;
  bool _isDrawerOpen = false;
  int _lastBranchIndex = -1;
  String? _activePlaylistDetailId;
  bool _autoRatingPromptScheduled = false;
  RouterDelegate<Object>? _attachedRouterDelegate;

  StatefulNavigationShell get navigationShell => widget.navigationShell;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      unawaited(_checkWebStoragePersistence());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final delegate = GoRouter.maybeOf(context)?.routerDelegate;
    if (!identical(delegate, _attachedRouterDelegate)) {
      _attachedRouterDelegate?.removeListener(_onRouterChanged);
      _attachedRouterDelegate = delegate;
      _attachedRouterDelegate?.addListener(_onRouterChanged);
    }
  }

  @override
  void dispose() {
    _attachedRouterDelegate?.removeListener(_onRouterChanged);
    _attachedRouterDelegate = null;
    super.dispose();
  }

  void _onRouterChanged() {
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    final config = router?.routerDelegate.currentConfiguration;
    final path = (config != null && config.isNotEmpty)
        ? config.last.matchedLocation
        : (config?.uri.path ?? '');
    final nextPlaylistId = navigationShell.currentIndex == 3
        ? _extractPlaylistDetailId(path)
        : null;
    if (nextPlaylistId != _activePlaylistDetailId) {
      setState(() => _activePlaylistDetailId = nextPlaylistId);
    }
    final supported = ref.read(inAppReviewSupportedProvider).value ?? false;
    _maybeScheduleAutoRatingPrompt(
      ref.read(libraryControllerProvider),
      inAppReviewSupported: supported,
    );
  }

  void _maybeScheduleAutoRatingPrompt(
    LibraryState library, {
    required bool inAppReviewSupported,
  }) {
    if (_autoRatingPromptScheduled || library.isLoading) return;
    if (!isEligibleForAutoInAppReview(
      library.settings,
      isSupported: inAppReviewSupported,
    )) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _autoRatingPromptScheduled || _isDrawerOpen) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      final latestSettings = ref.read(libraryControllerProvider).settings;
      if (!isEligibleForAutoInAppReview(
        latestSettings,
        isSupported: inAppReviewSupported,
      )) {
        return;
      }
      _autoRatingPromptScheduled = true;
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          if (!mounted) return;
          final currentSettings = ref.read(libraryControllerProvider).settings;
          if (_isDrawerOpen ||
              ModalRoute.of(context)?.isCurrent != true ||
              !isEligibleForAutoInAppReview(
                currentSettings,
                isSupported: inAppReviewSupported,
              )) {
            _autoRatingPromptScheduled = false;
            return;
          }
          unawaited(triggerInAppReview(ref));
        }),
      );
    });
  }

  Future<void> _checkWebStoragePersistence() async {
    await requestPersistentStorage();
    final persistent = await isStoragePersistent();
    var driveSignedIn = false;
    try {
      driveSignedIn = await ref.read(driveBackupClientProvider).isSignedIn();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isWebStorageNonPersistent = !persistent;
        _isDriveSignedIn = driveSignedIn;
      });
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
      // Do not hijack cold-start deep links already pushed on top of the shell.
      if (ModalRoute.of(context)?.isCurrent != true) return;
      switch (pref) {
        case HomeScreenPreference.topSongs:
          break;
        case HomeScreenPreference.songSearch:
          _onSelectTab(1);
        case HomeScreenPreference.customSongs:
          _onSelectTab(2);
        case HomeScreenPreference.playlists:
          _onSelectTab(3);
        case HomeScreenPreference.history:
          _onSelectTab(4);
        case HomeScreenPreference.songTree:
          unawaited(context.push(AppRoutes.artists));
        case HomeScreenPreference.latestSongs:
          unawaited(context.push(AppRoutes.latest));
        case HomeScreenPreference.favourites:
          _onSelectTab(3);
          unawaited(context.push(AppRoutes.favourites));
        case HomeScreenPreference.lastSong:
          final lastSong = library.history
              .where((h) => !h.isArtist)
              .firstOrNull;
          if (lastSong != null) {
            unawaited(
              context.push(songPreviewPath(lastSong.songRef)),
            );
          }
      }
    });
  }

  void _onSelectTab(int index) {
    final alreadyOnTab = index == navigationShell.currentIndex;
    navigationShell.goBranch(
      index,
      initialLocation: alreadyOnTab,
    );
    if (index == 1 && alreadyOnTab) {
      ref.read(searchFocusRequestProvider.notifier).requestFocus();
    } else if (index != 1) {
      FocusManager.instance.primaryFocus?.unfocus();
      if (!kIsWeb) {
        unawaited(
          SystemChannels.textInput.invokeMethod<void>('TextInput.hide'),
        );
      }
    }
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

  String _tabLabel(AppStrings s, int index) =>
      index == 2 ? s.drawerMySongs : _primaryTabLabel(s, index);

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final inAppReviewSupported =
        ref.watch(inAppReviewSupportedProvider).value ?? false;
    _maybeApplyHomeScreen(library);
    _maybeScheduleAutoRatingPrompt(
      library,
      inAppReviewSupported: inAppReviewSupported,
    );
    final currentBranch = navigationShell.currentIndex;
    if (_lastBranchIndex != currentBranch) {
      final previousBranch = _lastBranchIndex;
      _lastBranchIndex = currentBranch;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(activeShellTabProvider.notifier).setTab(currentBranch);
        if (previousBranch == 1) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
        if (currentBranch == 1 && previousBranch != -1) {
          ref.read(searchFocusRequestProvider.notifier).requestFocus();
        }
      });
    }
    final config = GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration;
    final currentPath = (config != null && config.isNotEmpty)
        ? config.last.matchedLocation
        : GoRouterState.of(context).uri.path;
    final playlistDetailId = navigationShell.currentIndex == 3
        ? _extractPlaylistDetailId(currentPath)
        : null;
    _activePlaylistDetailId = playlistDetailId;
    final currentTabLabel = _tabLabel(s, navigationShell.currentIndex);
    final showLangFilter =
        navigationShell.currentIndex == 0 || navigationShell.currentIndex == 1;
    final showClearHistory =
        navigationShell.currentIndex == 4 && library.history.isNotEmpty;
    final excludedCount = library.excludedLanguages.length;
    final cast = ref.watch(castControllerProvider);
    final colorScheme = Theme.of(context).colorScheme;

    final liveCastSong = cast.session?.song;
    final showSpectatorSyncInBanner = cast.isSpectator && liveCastSong != null;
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
                        showSpectatorSyncInBanner
                            ? 'SongCast #${cast.shortId} · ${liveCastSong.title}'
                            : 'SongCast #${cast.shortId} · ${cast.isPresenter ? s.liveCastPresenting : s.liveCastSpectating}',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (showSpectatorSyncInBanner)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: TextButton.icon(
                          key: const ValueKey<String>('shell_cast_sync_btn'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: colorScheme.onPrimaryContainer,
                          ),
                          onPressed: () => unawaited(
                            context.push('${AppRoutes.song}/cast/live'),
                          ),
                          icon: const Icon(Icons.sync, size: 15),
                          label: Text(s.t('Sync', 'Wróć')),
                        ),
                      ),
                    Text(
                      s.t('Lobby', 'Lobby'),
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

    final showStorageWarning =
        kIsWeb &&
        _isWebStorageNonPersistent &&
        !_dismissedStorageBanner &&
        (library.customSongs.isNotEmpty || library.playlists.isNotEmpty) &&
        !_isDriveSignedIn &&
        library.settings.lastDriveBackupTimestamp <= 0;

    final storageWarningBanner = showStorageWarning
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
                      setState(() => _dismissedStorageBanner = true);
                      unawaited(context.push(AppRoutes.settings));
                    },
                    child: Text(s.backupLabel),
                  ),
                  IconButton(
                    tooltip: s.dismissLabel,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () =>
                        setState(() => _dismissedStorageBanner = true),
                  ),
                ],
              ),
            ),
          )
        : null;

    final banners = <Widget>[
      ?liveCastBanner,
      ?storageWarningBanner,
    ];

    void handlePlaylistBack() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.playlists);
      }
    }

    final PreferredSizeWidget appBar = playlistDetailId != null
        ? PlaylistDetailAppBar(
            playlistId: playlistDetailId,
            leadingWidth: kMenuAndBackLeadingWidth,
            titleSpacing: 4,
            leading: SongbookMenuAndBackLeading(
              onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              onBack: handlePlaylistBack,
            ),
          )
        : AppBar(
            leading: SongbookMenuAndBackLeading(
              onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
            ),
            title: Text(
              navigationShell.currentIndex == 0 ? s.appTitle : currentTabLabel,
            ),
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
              if (showClearHistory)
                IconButton(
                  tooltip: s.t('Clear history', 'Wyczyść historię'),
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: () =>
                      unawaited(confirmClearHistoryDialog(context, ref)),
                ),
            ],
          );

    return PopScope(
      canPop:
          !_isDrawerOpen &&
          playlistDetailId == null &&
          navigationShell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
          _scaffoldKey.currentState!.closeDrawer();
          return;
        }
        if (playlistDetailId != null) {
          handlePlaylistBack();
          return;
        }
        if (navigationShell.currentIndex == 2 &&
            (ref.read(customSongsBackHandlerProvider)?.call() ?? false)) {
          return;
        }
        if (navigationShell.currentIndex != 0) {
          _onSelectTab(0);
        }
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) => _handleShellKey(context, ref, event),
        child: FocusTraversalGroup(
          child: SongbookChromeScaffold(
            scaffoldKey: _scaffoldKey,
            selectedTabIndex: navigationShell.currentIndex,
            onSelectTab: _onSelectTab,
            banners: banners,
            onDrawerChanged: (isOpen) {
              if (_isDrawerOpen != isOpen) {
                setState(() => _isDrawerOpen = isOpen);
              }
            },
            appBar: appBar,
            body: navigationShell,
          ),
        ),
      ),
    );
  }
}

class SongbookDrawer extends ConsumerWidget {
  const SongbookDrawer({
    super.key,
    this.currentTabIndex,
    this.onSelectTab,
  });

  final int? currentTabIndex;
  final ValueChanged<int>? onSelectTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final location = GoRouterState.of(context).uri.path;
    final colorScheme = Theme.of(context).colorScheme;
    final unreadFeedback = ref.watch(unreadFeedbackCountProvider);
    final isAdminSignedIn = ref.watch(
      adminAuthProvider.select((s) => s.isSignedIn),
    );

    String primaryTabLabel(int index) {
      return switch (index) {
        0 => s.tabTop,
        1 => s.tabSearch,
        2 => s.drawerMySongs,
        3 => s.tabPlaylists,
        4 => s.tabHistory,
        _ => _primaryTabs[index].label,
      };
    }

    String drawerLabel(String route, String fallback) {
      return switch (route) {
        AppRoutes.latest => s.tabLatest,
        AppRoutes.artists => s.tabArtists,
        AppRoutes.playlists => s.drawerPlaylists,
        AppRoutes.favourites => s.drawerFavourites,
        AppRoutes.history => s.drawerHistory,
        AppRoutes.proposals => s.drawerMyProposals,
        AppRoutes.cast => s.drawerSongCast,
        AppRoutes.chordDiagrams => s.drawerChordDiagrams,
        AppRoutes.tuner => s.drawerTuner,
        AppRoutes.settings => s.drawerSettings,
        AppRoutes.feedback => s.drawerFeedback,
        AppRoutes.admin => s.drawerAdmin,
        _ => fallback,
      };
    }

    Widget buildSectionHeader(String title) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
        child: Text(
          title,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: colorScheme.primary,
            fontWeight: FontWeight.w600,
            fontSize: 12.5,
          ),
        ),
      );
    }

    final itemTextStyle = Theme.of(context).textTheme.bodyLarge?.copyWith(
      fontSize: 15,
    );

    final isPrimaryTabRoute = _primaryTabs.any(
      (t) => location == t.route || location.startsWith('${t.route}/'),
    );

    Widget buildTabTile(int index) {
      final tab = _primaryTabs[index];
      final selected =
          isPrimaryTabRoute &&
          (currentTabIndex != null
              ? currentTabIndex == index
              : location == tab.route);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0.5),
        child: ListTile(
          dense: true,
          visualDensity: const VisualDensity(vertical: -2),
          minTileHeight: 42,
          minVerticalPadding: 2,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          shape: const StadiumBorder(),
          selectedTileColor: colorScheme.secondaryContainer,
          selectedColor: colorScheme.onSecondaryContainer,
          leading: Icon(selected ? tab.selectedIcon : tab.icon, size: 22),
          title: Text(primaryTabLabel(index), style: itemTextStyle),
          selected: selected,
          onTap: () {
            Scaffold.maybeOf(context)?.closeDrawer();
            if (onSelectTab != null) {
              onSelectTab!(index);
            } else {
              context.go(tab.route);
            }
          },
        ),
      );
    }

    Widget buildTile(
      _DrawerEntry entry, {
      int badgeCount = 0,
      VoidCallback? onTapOverride,
    }) {
      final selected = location == entry.route;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0.5),
        child: ListTile(
          dense: true,
          visualDensity: const VisualDensity(vertical: -2),
          minTileHeight: 42,
          minVerticalPadding: 2,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          shape: const StadiumBorder(),
          selectedTileColor: colorScheme.secondaryContainer,
          selectedColor: colorScheme.onSecondaryContainer,
          leading: badgeCount > 0
              ? Badge(
                  label: Text('$badgeCount'),
                  child: Icon(entry.icon, size: 22),
                )
              : Icon(entry.icon, size: 22),
          title: Text(
            drawerLabel(entry.route, entry.label),
            style: itemTextStyle,
          ),
          selected: selected,
          onTap: () {
            Scaffold.maybeOf(context)?.closeDrawer();
            if (onTapOverride != null) {
              onTapOverride();
              return;
            }
            if (!selected) {
              if (entry.route == AppRoutes.artists) {
                ref.read(selectedArtistProvider.notifier).clear();
              }
              unawaited(context.push(entry.route));
            }
          },
        ),
      );
    }

    final topPadding = MediaQuery.paddingOf(context).top;

    return Drawer(
      child: ListView(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 12),
        children: [
          // Colorful layered bokeh/gradient banner inspired by v1 nav_back.png
          SizedBox(
            height: 112 + topPadding,
            child: ClipRect(
              child: CustomPaint(
                painter: const _DrawerHeaderBackdropPainter(),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, topPadding + 16, 20, 16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                            child: const Icon(
                              Icons.music_note,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  s.appTitle,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 1.2,
                                      ),
                                ),
                                Text(
                                  s.appSubtitle,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Colors.white.withValues(
                                          alpha: 0.86,
                                        ),
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          buildSectionHeader(s.drawerSectionBrowse),
          buildTabTile(0), // Top
          buildTabTile(1), // Search
          for (final entry in _browseSecondaryEntries) buildTile(entry), // Latest, Artists
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0.5),
            child: ListTile(
              dense: true,
              visualDensity: const VisualDensity(vertical: -2),
              minTileHeight: 42,
              minVerticalPadding: 2,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const StadiumBorder(),
              leading: const Icon(Icons.shuffle, size: 22),
              title: Text(s.drawerRandom, style: itemTextStyle),
              onTap: () {
                final hostContext = Scaffold.maybeOf(context)?.context ?? context;
                Scaffold.maybeOf(context)?.closeDrawer();
                unawaited(openRandomSong(hostContext, ref));
              },
            ),
          ),
          const Divider(height: 8),
          buildSectionHeader(s.drawerSectionLibrary),
          buildTabTile(2), // My Songs
          buildTabTile(3), // Playlists
          buildTabTile(4), // History
          buildTile(
            _favouritesDrawerEntry,
            onTapOverride: () {
              if (onSelectTab != null) {
                onSelectTab!(3);
              } else {
                context.go(AppRoutes.playlists);
              }
              if (location != AppRoutes.favourites) {
                unawaited(context.push(AppRoutes.favourites));
              }
            },
          ),
          buildTile(_myProposalsDrawerEntry), // My Proposals
          const Divider(height: 8),
          buildSectionHeader(s.drawerSectionTools),
          for (final entry in _toolEntries)
            buildTile(
              entry,
              badgeCount: entry.route == AppRoutes.feedback
                  ? unreadFeedback
                  : 0,
            ),
          if (isAdminSignedIn) buildTile(_adminDrawerEntry),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0.5),
            child: ListTile(
              dense: true,
              visualDensity: const VisualDensity(vertical: -2),
              minTileHeight: 42,
              minVerticalPadding: 2,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const StadiumBorder(),
              leading: const SizedBox(width: 22),
              title: Text(
                '???',
                style: itemTextStyle?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.16),
                ),
              ),
              onTap: () {
                final hostContext =
                    Scaffold.maybeOf(context)?.context ?? context;
                Scaffold.maybeOf(context)?.closeDrawer();
                unawaited(showSecretCommandsDialog(hostContext));
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawerHeaderBackdropPainter extends CustomPainter {
  const _DrawerHeaderBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF0D2D6B),
          Color(0xFF1564C0),
          Color(0xFF1E88E5),
          Color(0xFF283593),
        ],
        stops: [0.0, 0.42, 0.78, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // Translucent layered colorful circles (modern nod to v1's nav_back.png)
    final circles = <(Offset, double, Color)>[
      (Offset(size.width * 0.14, size.height * 0.25), size.width * 0.30, const Color(0x3829B6F6)),
      (Offset(size.width * 0.52, size.height * 0.10), size.width * 0.34, const Color(0x3042A5F5)),
      (Offset(size.width * 0.88, size.height * 0.32), size.width * 0.36, const Color(0x407C4DFF)),
      (Offset(size.width * 0.72, size.height * 0.86), size.width * 0.32, const Color(0x3300ACC1)),
      (Offset(size.width * 0.28, size.height * 0.92), size.width * 0.28, const Color(0x2E3F51B5)),
      (Offset(size.width * 0.96, size.height * 0.88), size.width * 0.24, const Color(0x30FF7043)),
    ];
    for (final (center, radius, color) in circles) {
      canvas.drawCircle(center, radius, Paint()..color = color);
    }

    // Subtle bottom scrim so white title text always has high contrast
    final scrimPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.black.withValues(alpha: 0.32),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, scrimPaint);
  }

  @override
  bool shouldRepaint(covariant _DrawerHeaderBackdropPainter oldDelegate) =>
      false;
}
