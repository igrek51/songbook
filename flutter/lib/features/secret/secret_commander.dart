import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_log_buffer.dart';
import '../../core/models/models.dart';
import '../../core/storage/device_identity_service.dart';
import '../../core/storage/migration/legacy_v1_auto_migrator.dart';
import '../../core/storage/storage_providers.dart';
import '../../core/storage/user_data_store.dart';
import '../../platform/platform_bridge.dart';
import '../account/account_service.dart';
import '../admin/admin_service.dart';
import '../catalog/library_controller.dart';

@immutable
class SecretCommandResult {
  const SecretCommandResult({
    required this.message,
    this.isError = false,
    this.openAdminPanel = false,
    this.openLogsViewer = false,
  });

  final String message;
  final bool isError;
  final bool openAdminPanel;
  final bool openLogsViewer;
}

/// Safe Secret Command dispatcher for power-user diagnostics and admin sign-in.
/// Intentionally omits unsafe/removed legacy commands (`shell`, `unlock`, `ad`,
/// `shop`, `bt-share`, `firebase`).
class SecretCommander {
  static const Set<String> _removedLegacyCommands = {
    'shell',
    'unlock',
    'ad',
    'ads',
    'shop',
    'billing',
    'bt-share',
    'firebase',
  };

  // Hidden admin & test commands (kept out of `help` output):
  // - login <token> : Sign in to the Admin Panel with a scoped token
  // - logout : Sign out of the Admin Panel
  // - admin : Open the Admin Panel
  // - play-store-rate : Request the native Google Play In-App Review sheet (testing)
  static const String helpText = '''Available commands:
- help : Show this list
- udid : Show redacted device ID (use "udid full" for full ID)
- udid set <id> : Set custom device ID (16+ chars)
- reset config : Restore default app settings
- reset songs : Re-sync the public song catalog
- reset user : Clear local custom songs, playlists, favourites, and history
- logs [clear] : Open or clear the in-app session log viewer
- v1 [status|retry] : Inspect or re-run Android v1 data migration
- moo : Say hi to the Songbook cow''';

  static final RegExp _cowRegex = RegExp(r'^(mo+|mu+)$');

  static const String _cowArt = r'''
 __________________________
/ Congratulations!         \
| You have found a         |
\ secret Cow Level.        /
 --------------------------
        \   ^__^
         \  (oo)\_______
            (__)\       )\/\
                ||----w |
                ||     ||''';

  Future<SecretCommandResult> execute(WidgetRef ref, String rawInput) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return const SecretCommandResult(
        message: 'Enter a command.',
        isError: true,
      );
    }

    final parts = trimmed.split(RegExp(r'\s+'));
    final cmd = parts.first.toLowerCase();
    final isSensitiveSet =
        (cmd == 'udid' || cmd == 'device') &&
        parts.length >= 3 &&
        parts[1].toLowerCase() == 'set';
    AppLogBuffer.instance.log(
      cmd == 'login' || (cmd == 'admin' && parts.length > 2)
          ? 'secret: $cmd <redacted>'
          : isSensitiveSet
          ? 'secret: $cmd set <redacted>'
          : 'secret: $trimmed',
    );

    if (_removedLegacyCommands.contains(cmd)) {
      return SecretCommandResult(
        message:
            'Command "$cmd" was removed in Songbook v2 for security and F-Droid compliance.',
        isError: true,
      );
    }

    if (_cowRegex.hasMatch(cmd) || cmd == 'dupa' || cmd == 'okon') {
      return const SecretCommandResult(message: _cowArt);
    }

    switch (cmd) {
      case 'help' || '?':
        return const SecretCommandResult(message: helpText);

      case 'logs':
        if (parts.length >= 2 && parts[1].toLowerCase() == 'clear') {
          AppLogBuffer.instance.clear();
          return const SecretCommandResult(message: 'Session logs cleared.');
        }
        return SecretCommandResult(
          message: AppLogBuffer.instance.dumpReversed(),
          openLogsViewer: true,
        );

      case 'admin':
        if (parts.length >= 2 && parts[1].toLowerCase() == 'login') {
          if (parts.length < 3) {
            return const SecretCommandResult(
              message: 'Usage: admin login <token>',
              isError: true,
            );
          }
          return _login(ref, parts.sublist(2).join(' '));
        }
        if (parts.length >= 2 && parts[1].toLowerCase() == 'logout') {
          return _logout(ref);
        }
        return const SecretCommandResult(
          message: 'Opening Admin Panel...',
          openAdminPanel: true,
        );

      case 'login':
        if (parts.length < 2) {
          return const SecretCommandResult(
            message: 'Usage: login <admin-token>',
            isError: true,
          );
        }
        return _login(ref, parts.sublist(1).join(' '));

      case 'logout':
        return _logout(ref);

      case 'play-store-rate':
        final bridge = ref.read(platformBridgeProvider);
        final supported = await bridge.isInAppReviewSupported();
        if (!supported) {
          return const SecretCommandResult(
            message:
                'Google Play In-App Review is only available in the Android Play Store build.',
            isError: true,
          );
        }
        final launched = await bridge.requestInAppReview();
        return launched
            ? const SecretCommandResult(
                message: 'Requested Google Play In-App Review bottom sheet.',
              )
            : const SecretCommandResult(
                message: 'Google Play In-App Review could not be launched.',
                isError: true,
              );

      case 'udid' || 'device':
        final identity = ref.read(deviceIdentityServiceProvider);
        final unreadNotifier = ref.read(unreadFeedbackCountProvider.notifier);
        if (parts.length >= 3 && parts[1].toLowerCase() == 'set') {
          final nextId = parts.sublist(2).join('').trim();
          final ok = await identity.setDeviceId(nextId);
          if (!ok) {
            return const SecretCommandResult(
              message: 'Device ID must be at least 16 characters.',
              isError: true,
            );
          }
          try {
            await unreadNotifier.refresh();
          } catch (_) {}
          return SecretCommandResult(
            message:
                'Device ID updated to ${DeviceIdentityService.redactSecret(nextId)}.',
          );
        }
        final current = await identity.getOrCreateDeviceId();
        final showFull = parts.length >= 2 && parts[1].toLowerCase() == 'full';
        return SecretCommandResult(
          message: showFull
              ? 'Device ID: $current'
              : 'Device ID: ${DeviceIdentityService.redactSecret(current)} (run "udid full" to reveal)',
        );

      case 'reset':
        if (parts.length < 2) {
          return const SecretCommandResult(
            message: 'Usage: reset config | reset songs | reset user',
            isError: true,
          );
        }
        final target = parts[1].toLowerCase();
        if (target == 'config') {
          await ref
              .read(libraryControllerProvider.notifier)
              .updateSettings(AppSettings());
          return const SecretCommandResult(
            message: 'App settings restored to defaults.',
          );
        }
        if (target == 'songs') {
          final result = await ref
              .read(libraryControllerProvider.notifier)
              .syncCatalog(forceFull: true);
          return SecretCommandResult(
            message: result == null
                ? 'Catalog sync could not complete (offline or server error).'
                : 'Public catalog re-synced (revision ${result.syncState.lastRevision}).',
            isError: result == null,
          );
        }
        if (target == 'user') {
          final currentSettings = ref.read(libraryControllerProvider).settings;
          final userStore = ref.read(userDataStoreProvider);
          final libraryNotifier = ref.read(libraryControllerProvider.notifier);
          final kv = ref.read(secureKvStoreProvider);
          await userStore.importSnapshot(
            UserDataSnapshot(
              settings: currentSettings.copyWith(keepCustomSongsInSync: false),
            ),
            replace: true,
          );
          await kv.delete('crosstrack_session_id');
          await libraryNotifier.reloadFromStore();
          return const SecretCommandResult(
            message:
                'Cleared local custom songs, playlists, favorites, and history.',
          );
        }
        return SecretCommandResult(
          message: 'Unknown reset target "$target". Try config, songs, or user.',
          isError: true,
        );

      case 'v1':
        final sub = parts.length >= 2 ? parts[1].toLowerCase() : 'status';
        final migrator = ref.read(legacyV1AutoMigratorProvider);
        if (sub == 'retry') {
          try {
            final report = await ref
                .read(libraryControllerProvider.notifier)
                .reimportFromLegacyV1();
            if (report == null) {
              return const SecretCommandResult(
                message: 'No legacy v1 files found on this device.',
              );
            }
            return SecretCommandResult(
              message:
                  'Re-imported from v1: ${report.customSongsCount} custom songs, '
                  '${report.playlistsCount} playlists, ${report.favouritesCount} favorites'
                  '${report.warnings.isNotEmpty ? '\nWarnings:\n- ${report.warnings.join('\n- ')}' : ''}',
            );
          } catch (e) {
            return SecretCommandResult(
              message: 'v1 re-import failed: $e',
              isError: true,
            );
          }
        }
        if (sub == 'status') {
          final status = await migrator.getStoredStatus();
          final scan = await migrator.inspectDeviceV1Data();
          final lines = <String>[
            'v1 migration status: ${status?.state ?? 'none'}',
            if (status != null)
              'Last migrated: ${status.customSongsMigrated} songs, '
                  '${status.playlistsMigrated} playlists, '
                  '${status.favouritesMigrated} favorites',
            'Detected v1 files: ${scan.filesByName.keys.join(', ').isEmpty ? '(none)' : scan.filesByName.keys.join(', ')}',
            'Daily backups: ${scan.dailyCustomSongBackups.length}',
            if (status?.error != null) 'Error: ${status!.error}',
            if (status != null && status.warnings.isNotEmpty)
              'Warnings: ${status.warnings.join('; ')}',
          ];
          return SecretCommandResult(message: lines.join('\n'));
        }
        return SecretCommandResult(
          message: 'Unknown v1 subcommand "$sub". Try "v1 status" or "v1 retry".',
          isError: true,
        );

      default:
        return SecretCommandResult(
          message: 'Unknown command "$cmd".',
          isError: true,
        );
    }
  }

  Future<SecretCommandResult> _login(WidgetRef ref, String token) async {
    try {
      final info = await ref.read(adminAuthProvider.notifier).signIn(token);
      return SecretCommandResult(
        message: 'Signed in as admin token "${info.name}".',
        openAdminPanel: true,
      );
    } catch (e) {
      return SecretCommandResult(
        message: 'Admin login failed: $e',
        isError: true,
      );
    }
  }

  Future<SecretCommandResult> _logout(WidgetRef ref) async {
    await ref.read(adminAuthProvider.notifier).signOut();
    return const SecretCommandResult(
      message: 'Signed out of Admin Panel.',
    );
  }
}
