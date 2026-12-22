import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../l10n/app_strings.dart';
import '../catalog/library_controller.dart';
import '../settings/backup_service.dart';

Future<void> showCrossTrackSheet(BuildContext context, WidgetRef ref) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => const _CrossTrackSheetBody(),
  );
}

class _CrossTrackSheetBody extends ConsumerStatefulWidget {
  const _CrossTrackSheetBody();

  @override
  ConsumerState<_CrossTrackSheetBody> createState() =>
      _CrossTrackSheetBodyState();
}

class _CrossTrackSheetBodyState extends ConsumerState<_CrossTrackSheetBody> {
  bool _driveSignedIn = false;
  bool _loading = true;
  bool _syncing = false;
  String? _statusMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDriveStatus());
  }

  Future<void> _loadDriveStatus() async {
    final driveClient = ref.read(driveBackupClientProvider);
    await driveClient.resolveConfiguration();
    final driveSignedIn = await driveClient.isSignedIn();
    if (!mounted) return;
    setState(() {
      _driveSignedIn = driveSignedIn;
      _loading = false;
    });
  }

  String _plSongs(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (count == 1) return '1 piosenka';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$count piosenki';
    }
    return '$count piosenek';
  }

  Future<void> _syncDriveNow() async {
    setState(() {
      _syncing = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final result = await ref
          .read(libraryControllerProvider.notifier)
          .syncWithDriveNow(forcePull: true);
      if (!mounted) return;
      final s = AppStrings.of(context);
      final summary = result == null
          ? s.t('Sync already in progress.', 'Synchronizacja jest już w toku.')
          : result.upToDate
          ? s.t(
              'Already up to date (${result.customSongsCount} songs).',
              'Wszystko jest aktualne (${_plSongs(result.customSongsCount)}).',
            )
          : s.t(
              'Google Drive synced (${result.customSongsCount} songs · '
                  '${result.pulled ? 'pulled' : ''}'
                  '${result.pulled && result.pushed ? ' & ' : ''}'
                  '${result.pushed ? 'pushed' : ''}).',
              'Zsynchronizowano z Dyskiem Google (${_plSongs(result.customSongsCount)} · '
                  '${result.pulled ? 'pobrano' : ''}'
                  '${result.pulled && result.pushed ? ' i ' : ''}'
                  '${result.pushed ? 'wysłano' : ''}).',
            );
      setState(() {
        _syncing = false;
        _statusMessage = summary;
      });
    } catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _syncing = false;
        _errorMessage = s.t(
          'Google Drive sync failed: $e',
          'Błąd synchronizacji z Dyskiem Google: $e',
        );
      });
    }
  }

  String _formatLastSync(AppStrings s, int ms) {
    if (ms <= 0) return s.t('Not synced yet', 'Jeszcze nie synchronizowano');
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
    return s.t('Last sync: $stamp', 'Ostatnia synchronizacja: $stamp');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final library = ref.watch(libraryControllerProvider);
    final settings = library.settings;
    final busy = _syncing || library.isDriveSyncing;
    final viewInsets = MediaQuery.viewInsetsOf(context);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.sync_alt, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.t('CrossTrack Sync', 'Synchronizacja CrossTrack'),
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          s.t(
                            'Per-song Last-Write-Wins sync across Android, Web, and Desktop via Google Drive',
                            'Synchronizacja piosenek (nowsza wersja wygrywa) między Androidem, Webem i komputerem przez Dysk Google',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.add_to_drive,
                              size: 20,
                              color: _driveSignedIn
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                s.t(
                                  'Google Drive Sync',
                                  'Synchronizacja z Dyskiem Google',
                                ),
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _driveSignedIn
                              ? s.t(
                                  'Connected · Songbook/songbook-custom-songs.json · ${_formatLastSync(s, settings.lastDriveBackupTimestamp)}',
                                  'Połączono · Songbook/songbook-custom-songs.json · ${_formatLastSync(s, settings.lastDriveBackupTimestamp)}',
                                )
                              : s.t(
                                  'Sync custom songs, playlists, and favorites permanently via your Google Drive without storing data on Songbook servers.',
                                  'Synchronizuj własne piosenki, playlisty i ulubione przez swój Dysk Google bez przechowywania danych na serwerach Songbook.',
                                ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_driveSignedIn) ...[
                          FilledButton.icon(
                            onPressed: busy ? null : _syncDriveNow,
                            icon: busy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.sync),
                            label: Text(
                              busy
                                  ? s.t('Syncing...', 'Synchronizowanie...')
                                  : s.t(
                                      'Sync with Google Drive now',
                                      'Synchronizuj z Dyskiem Google',
                                    ),
                            ),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              s.t(
                                'Sync custom songs after edits',
                                'Synchronizuj własne piosenki po zmianach',
                              ),
                            ),
                            subtitle: Text(
                              s.t(
                                'Debounced automatic sync across devices',
                                'Automatyczna synchronizacja między urządzeniami',
                              ),
                            ),
                            value: settings.keepCustomSongsInSync,
                            onChanged: (enabled) => unawaited(
                              ref
                                  .read(libraryControllerProvider.notifier)
                                  .updateSettings(
                                    settings.copyWith(
                                      keepCustomSongsInSync: enabled,
                                    ),
                                    triggerAutoBackup: false,
                                  ),
                            ),
                          ),
                        ] else
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop();
                              unawaited(
                                context.push(
                                  '${AppRoutes.settings}?category=backup',
                                ),
                              );
                            },
                            icon: const Icon(Icons.settings_outlined, size: 18),
                            label: Text(
                              s.t(
                                'Connect Google Drive in Settings',
                                'Połącz Dysk Google w Ustawieniach',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (_statusMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _statusMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              if (_errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _errorMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
