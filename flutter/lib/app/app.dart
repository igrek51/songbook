import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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

class _SongbookAppState extends ConsumerState<SongbookApp> {
  StreamSubscription<PlatformEvent>? _platformSub;
  bool _deepLinksInitialized = false;

  void _ensureDeepLinkListener() {
    if (_deepLinksInitialized) return;
    _deepLinksInitialized = true;
    final bridge = ref.read(platformBridgeProvider);
    final webOAuthUri = consumeWebOAuthCallbackUri();
    if (webOAuthUri != null) {
      unawaited(_completeDriveOAuthCallback(webOAuthUri));
    }
    unawaited(_handleInitialDeepLink(bridge));
    _platformSub = bridge.events.listen((event) {
      if (event.type == PlatformEventType.deepLink) {
        _navigateToDeepLink(event.payload);
      }
    });
  }

  Future<void> _handleInitialDeepLink(PlatformBridge bridge) async {
    final initial = await bridge.getInitialDeepLink();
    if (!mounted) return;
    _navigateToDeepLink(initial);
  }

  Future<void> _completeDriveOAuthCallback(Uri uri) async {
    try {
      final ok = await ref
          .read(driveBackupClientProvider)
          .completeAuthorizationCallback(uri);
      if (ok) {
        await ref
            .read(libraryControllerProvider.notifier)
            .syncWithDriveNow(forcePull: true);
      }
    } catch (_) {}
  }

  void _navigateToDeepLink(String? rawUrl) {
    if (rawUrl != null && rawUrl.contains('code=')) {
      final parsed = Uri.tryParse(rawUrl.trim());
      if (parsed != null && parsed.queryParameters.containsKey('code')) {
        unawaited(_completeDriveOAuthCallback(parsed));
        return;
      }
    }
    final route = parseSongbookDeepLink(rawUrl);
    if (route == null) return;
    ref.read(appRouterProvider).push(route);
  }

  @override
  void dispose() {
    unawaited(_platformSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureDeepLinkListener();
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
