import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/logging/app_log_buffer.dart';
import '../core/storage/storage_providers.dart';
import '../features/cast/cast_controller.dart';
import '../features/catalog/library_controller.dart';
import '../features/settings/backup_service.dart';
import '../l10n/app_strings.dart';
import '../platform/client_info.dart';
import '../platform/drive_oauth_helper.dart';
import '../platform/platform_bridge.dart';
import '../platform/window_setup.dart';
import 'error_feedback.dart';
import 'router.dart';
import 'theme.dart';

class _ToggleWindowPresetIntent extends Intent {
  const _ToggleWindowPresetIntent();
}

class SongbookApp extends ConsumerStatefulWidget {
  const SongbookApp({super.key});

  @override
  ConsumerState<SongbookApp> createState() => _SongbookAppState();
}

class _SongbookAppState extends ConsumerState<SongbookApp>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<PlatformEvent>? _platformSub;
  bool _deepLinksInitialized = false;
  bool _versionPromptChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  bool _hasFocusedEditableText() {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (kIsWeb) return;
    if (state == AppLifecycleState.paused) {
      // Close any open IME cleanly when backgrounding so Android does not
      // leave stale bottom keyboard insets upon returning to the app.
      FocusManager.instance.primaryFocus?.unfocus();
      unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
    } else if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_hasFocusedEditableText()) {
          unawaited(
            SystemChannels.textInput.invokeMethod<void>('TextInput.hide'),
          );
        }
      });
    }
  }

  void _ensureDeepLinkListener() {
    if (_deepLinksInitialized) return;
    _deepLinksInitialized = true;
    final bridge = ref.read(platformBridgeProvider);
    final webOAuthUri = peekWebOAuthCallbackUri();
    if (webOAuthUri != null) {
      unawaited(_handleWebOAuthCallback(webOAuthUri));
    }
    unawaited(_handleInitialDeepLink(bridge));
    _platformSub = bridge.events.listen((event) {
      if (event.type == PlatformEventType.deepLink) {
        _navigateToDeepLink(event.payload);
      }
    });
  }

  Future<void> _handleWebOAuthCallback(Uri uri) async {
    final driveClient = ref.read(driveBackupClientProvider);
    // Only strip `?code=` on Web when this browser actually started a PKCE flow.
    if (!await driveClient.hasPendingAuthorization()) {
      return;
    }
    clearWebOAuthCallbackFromUrl();
    await _completeDriveOAuthCallback(uri);
  }

  Future<void> _handleInitialDeepLink(PlatformBridge bridge) async {
    final initial = await bridge.getInitialDeepLink();
    if (!mounted) return;
    _navigateToDeepLink(initial);
  }

  void _ensureVersionChangelogCheck() {
    if (_versionPromptChecked) return;
    _versionPromptChecked = true;
    unawaited(_checkVersionChangelogPrompt());
  }

  Future<void> _checkVersionChangelogPrompt() async {
    try {
      final libraryNotifier = ref.read(libraryControllerProvider.notifier);
      await libraryNotifier.initialized;
      if (!mounted) return;
      final kv = ref.read(secureKvStoreProvider);
      final lastSeen = await kv.read(kLastSeenAppVersionKvKey);
      if (!mounted) return;
      final shouldShow = shouldShowChangelogPrompt(
        lastSeenVersion: lastSeen,
        currentVersion: kAppVersion,
      );
      if (lastSeen?.trim() != kAppVersion) {
        await kv.write(kLastSeenAppVersionKvKey, kAppVersion);
      }
      if (!shouldShow || !mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final messenger = _scaffoldMessengerKey.currentState;
        if (messenger == null) return;
        final s = _currentStrings();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 7),
              persist: false,
              content: Text(
                s.t(
                  'Updated to Songbook $kAppVersion',
                  'Zaktualizowano do Songbook $kAppVersion',
                ),
              ),
              action: SnackBarAction(
                label: s.t('Changelog', 'Zmiany'),
                onPressed: () => unawaited(
                  ref
                      .read(platformBridgeProvider)
                      .openExternalUrl(kSongbookChangelogUrl),
                ),
              ),
            ),
          );
      });
    } catch (e) {
      AppLogBuffer.instance.log(
        'Changelog version check failed: $e',
        level: 'WARN',
      );
    }
  }

  AppStrings _currentStrings() {
    final appLang = ref.read(libraryControllerProvider).settings.appLanguage;
    final locale =
        localeFromAppLanguage(appLang) ?? PlatformDispatcher.instance.locale;
    return AppStrings(locale);
  }

  String _currentRoutePath() {
    final config = ref.read(appRouterProvider).routerDelegate.currentConfiguration;
    if (config.isEmpty) return config.uri.path;
    return config.last.matchedLocation;
  }

  void _showCastRoomEventSnackBar(CastRoomEvent event) {
    if (!mounted) return;
    final messenger = _scaffoldMessengerKey.currentState;
    if (messenger == null) return;
    final s = _currentStrings();
    final name = event.memberName.trim();

    String message;
    SnackBarAction? action;
    Duration duration = const Duration(milliseconds: 3500);

    switch (event.kind) {
      case CastRoomEventKind.rejoined:
        message = name.isNotEmpty
            ? s.t('Welcome back, $name!', 'Witaj z powrotem, $name!')
            : s.t('Welcome back!', 'Witaj z powrotem!');
      case CastRoomEventKind.chatMessage:
        final text = event.text.trim();
        if (text.isEmpty) return;
        message = name.isNotEmpty ? '$name: $text' : text;
        duration = const Duration(seconds: 4);
        action = SnackBarAction(
          label: s.t('OPEN', 'OTWÓRZ'),
          onPressed: () {
            final router = ref.read(appRouterProvider);
            final currentPath = _currentRoutePath();
            if (currentPath != AppRoutes.cast &&
                !currentPath.startsWith('${AppRoutes.cast}/')) {
              unawaited(router.push(AppRoutes.cast));
            }
          },
        );
      case CastRoomEventKind.memberJoined:
        if (name.isEmpty) return;
        message = s.t(
          '$name joined the room',
          '$name dołączył(a) do pokoju',
        );
      case CastRoomEventKind.memberLeft:
        if (name.isEmpty) return;
        message = s.t(
          '$name left the room',
          '$name opuścił(a) pokój',
        );
      case CastRoomEventKind.songPresented:
        final title = event.songTitle.trim();
        if (title.isEmpty) return;
        message = name.isNotEmpty
            ? s.t('$name presents: $title', '$name prezentuje: $title')
            : s.t('Now playing: $title', 'Teraz odtwarzane: $title');
        duration = const Duration(seconds: 4);
        final currentPath = _currentRoutePath();
        if (currentPath != '${AppRoutes.song}/cast/live') {
          action = SnackBarAction(
            label: s.t('OPEN', 'OTWÓRZ'),
            onPressed: () {
              final router = ref.read(appRouterProvider);
              if (_currentRoutePath() != '${AppRoutes.song}/cast/live') {
                unawaited(router.push('${AppRoutes.song}/cast/live'));
              }
            },
          );
        }
      case CastRoomEventKind.presenterPromoted:
        message = event.isSelf
            ? s.t('You are now a Presenter', 'Jesteś teraz Prezenterem')
            : (name.isNotEmpty
                  ? s.t(
                      '$name is now a Presenter',
                      '$name jest teraz Prezenterem',
                    )
                  : s.t('New Presenter added', 'Dodano nowego Prezentera'));
    }

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: duration,
          persist: false,
          content: Text(
            message,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          action: action,
        ),
      );
  }

  void _showCastErrorSnackBar(CastErrorEvent event) {
    if (!mounted) return;
    final messenger = _scaffoldMessengerKey.currentState;
    final navigator = ref
        .read(appRouterProvider)
        .routerDelegate
        .navigatorKey
        .currentState;
    if (messenger == null || navigator == null) return;
    showCommunicationErrorSnackBarWithKeys(
      messenger: messenger,
      navigator: navigator,
      strings: _currentStrings(),
      error: event.error,
      contextMessage: event.contextMessage,
    );
  }

  Future<void> _completeDriveOAuthCallback(Uri uri) async {
    final driveClient = ref.read(driveBackupClientProvider);
    final bool ok;
    try {
      ok = await driveClient.completeAuthorizationCallback(uri);
    } catch (e) {
      AppLogBuffer.instance.log(
        'Google Drive OAuth callback failed: $e',
        level: 'WARN',
      );
      driveClient.notifyAuthError(e.toString());
      return;
    }
    if (!ok) return;
    if (mounted) {
      final router = ref.read(appRouterProvider);
      final currentPath = _currentRoutePath();
      if (currentPath != AppRoutes.settings) {
        unawaited(router.push('${AppRoutes.settings}?category=backup'));
      }
      final s = _currentStrings();
      final messenger = _scaffoldMessengerKey.currentState;
      if (messenger != null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                s.t(
                  'Connected to Google Drive.',
                  'Połączono z Dyskiem Google.',
                ),
              ),
            ),
          );
      }
    }
    try {
      final libraryNotifier = ref.read(libraryControllerProvider.notifier);
      await libraryNotifier.initialized;
      await libraryNotifier.enableDriveAutoSyncDefaultsIfFirstSignIn();
      await libraryNotifier.syncWithDriveNow(forcePull: true);
    } catch (e) {
      AppLogBuffer.instance.log(
        'Post-sign-in Google Drive sync failed: $e',
        level: 'WARN',
      );
    }
  }

  void _navigateToDeepLink(String? rawUrl) {
    if (rawUrl != null) {
      final parsed = Uri.tryParse(rawUrl.trim());
      if (parsed != null) {
        final isOAuthPath =
            parsed.path.contains('/oauth/android') ||
            (parsed.scheme == 'songbook' && parsed.host == 'oauth');
        if (isOAuthPath && parsed.queryParameters.containsKey('code')) {
          unawaited(_completeDriveOAuthCallback(parsed));
          return;
        }
        if (isOAuthPath && parsed.queryParameters.containsKey('error')) {
          final err = parsed.queryParameters['error'] ?? 'access_denied';
          final driveClient = ref.read(driveBackupClientProvider);
          unawaited(driveClient.cancelPendingAuthorization());
          driveClient.notifyAuthError(err);
          return;
        }
      }
    }
    final route = parseSongbookDeepLink(rawUrl);
    if (route == null) return;
    final router = ref.read(appRouterProvider);
    if (const {
      AppRoutes.top,
      AppRoutes.search,
      AppRoutes.customSongs,
      AppRoutes.playlists,
      AppRoutes.history,
    }.contains(route)) {
      router.go(route);
    } else {
      router.push(route);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_platformSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureDeepLinkListener();
    _ensureVersionChangelogCheck();
    ref.listen<CastRoomEvent?>(
      castControllerProvider.select((s) => s.latestEvent),
      (prev, next) {
        if (next == null || next.id == prev?.id) return;
        _showCastRoomEventSnackBar(next);
      },
    );
    ref.listen<CastErrorEvent?>(
      castControllerProvider.select((s) => s.latestErrorEvent),
      (prev, next) {
        if (next == null || next.id == prev?.id) return;
        _showCastErrorSnackBar(next);
      },
    );
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    final pureBlack = ref.watch(pureBlackThemeProvider);
    final appLanguage = ref.watch(
      libraryControllerProvider.select((s) => s.settings.appLanguage),
    );
    final resolvedLocale = localeFromAppLanguage(appLanguage);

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
          scaffoldMessengerKey: _scaffoldMessengerKey,
          title: 'Songbook',
          debugShowCheckedModeBanner: false,
          locale: resolvedLocale,
          supportedLocales: kSupportedAppLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          theme: buildSongbookTheme(Brightness.light),
          darkTheme: buildSongbookTheme(Brightness.dark, pureBlack: pureBlack),
          themeMode: themeMode,
          routerConfig: router,
        ),
      ),
    );
  }
}
