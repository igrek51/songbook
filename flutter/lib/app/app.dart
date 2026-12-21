import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/logging/app_log_buffer.dart';
import '../features/cast/cast_controller.dart';
import '../features/cast/cast_models.dart';
import '../features/catalog/library_controller.dart';
import '../features/settings/backup_service.dart';
import '../l10n/app_strings.dart';
import '../platform/drive_oauth_helper.dart';
import '../platform/platform_bridge.dart';
import '../platform/window_setup.dart';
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

  void _showCastRejoinSnackBar(String rawMemberName) {
    if (!mounted) return;
    final messenger = _scaffoldMessengerKey.currentState;
    if (messenger == null) return;
    final name = rawMemberName.trim();
    final s = _currentStrings();
    final text = name.isNotEmpty
        ? s.t('Welcome back, $name!', 'Witaj z powrotem, $name!')
        : s.t('Welcome back!', 'Witaj z powrotem!');
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _showCastChatSnackBar(CastChatMessage message) {
    if (!mounted) return;
    final messenger = _scaffoldMessengerKey.currentState;
    if (messenger == null) return;
    final text = message.text.trim();
    if (text.isEmpty) return;
    final author = message.author.trim();
    final formatted = author.isNotEmpty ? '$author: $text' : text;
    final s = _currentStrings();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            formatted,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          action: SnackBarAction(
            label: s.t('OPEN', 'OTWÓRZ'),
            onPressed: () {
              final router = ref.read(appRouterProvider);
              final currentPath = _currentRoutePath();
              if (currentPath != AppRoutes.cast &&
                  !currentPath.startsWith('${AppRoutes.cast}/')) {
                unawaited(router.push(AppRoutes.cast));
              }
            },
          ),
        ),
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
        if (parsed.queryParameters.containsKey('code')) {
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
    ref.read(appRouterProvider).push(route);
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
    ref.listen<CastChatNotification?>(
      castControllerProvider.select((s) => s.latestIncomingChat),
      (prev, next) {
        if (next == null || next.id == prev?.id) return;
        _showCastChatSnackBar(next.message);
      },
    );
    ref.listen<CastRejoinNotification?>(
      castControllerProvider.select((s) => s.latestRejoin),
      (prev, next) {
        if (next == null || next.id == prev?.id) return;
        _showCastRejoinSnackBar(next.memberName);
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
