import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../l10n/app_strings.dart';
import '../catalog/library_controller.dart';
import '../settings/backup_service.dart';
import 'cross_track_service.dart';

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
  final TextEditingController _joinController = TextEditingController();
  String? _sessionId;
  bool _driveSignedIn = false;
  bool _loading = true;
  bool _syncing = false;
  String? _statusMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSession());
  }

  Future<void> _loadSession() async {
    final id = await ref.read(crossTrackServiceProvider).getActiveSessionId();
    final driveClient = ref.read(driveBackupClientProvider);
    await driveClient.resolveConfiguration();
    final driveSignedIn = await driveClient.isSignedIn();
    if (!mounted) return;
    setState(() {
      _sessionId = id;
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

  Future<void> _startSession() async {
    setState(() {
      _syncing = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final service = ref.read(crossTrackServiceProvider);
      final id = await service.createOrReuseSession();
      final result = await service.syncNow(explicitSessionId: id);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _sessionId = id;
        _syncing = false;
        _statusMessage = s.t(
          'Session active · pulled ${result.pulledCount}, pushed ${result.pushedCount}',
          'Sesja aktywna · pobrano ${result.pulledCount}, wysłano ${result.pushedCount}',
        );
      });
    } catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _syncing = false;
        _errorMessage = s.t(
          'Could not start CrossTrack session: $e',
          'Nie udało się rozpocząć sesji CrossTrack: $e',
        );
      });
    }
  }

  Future<void> _joinSession() async {
    final code = CrossTrackService.normalizeSessionInput(_joinController.text);
    if (code.isEmpty) return;
    setState(() {
      _syncing = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    final service = ref.read(crossTrackServiceProvider);
    final previousSessionId = await service.getActiveSessionId();
    try {
      await service.joinSession(code);
      final result = await service.syncNow(
        explicitSessionId: code,
        recreateOnNotFound: false,
      );
      final activeId = await service.getActiveSessionId() ?? code;
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      final s = AppStrings.of(context);
      _joinController.clear();
      setState(() {
        _sessionId = activeId;
        _syncing = false;
        _statusMessage = s.t(
          'Joined & synced · pulled ${result.pulledCount}, pushed ${result.pushedCount}',
          'Dołączono i zsynchronizowano · pobrano ${result.pulledCount}, wysłano ${result.pushedCount}',
        );
      });
    } catch (e) {
      if (previousSessionId != null) {
        await service.joinSession(previousSessionId);
      } else {
        await service.leaveSession();
      }
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _syncing = false;
        _errorMessage = s.t(
          'Could not join session: $e',
          'Nie udało się dołączyć do sesji: $e',
        );
      });
    }
  }

  Future<void> _syncNow() async {
    setState(() {
      _syncing = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final service = ref.read(crossTrackServiceProvider);
      final result = await service.syncNow();
      final activeId = await service.getActiveSessionId();
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _sessionId = activeId;
        _syncing = false;
        _statusMessage = s.t(
          'Synced · pulled ${result.pulledCount}, pushed ${result.pushedCount}',
          'Zsynchronizowano · pobrano ${result.pulledCount}, wysłano ${result.pushedCount}',
        );
      });
    } catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _syncing = false;
        _errorMessage = s.t('Sync failed: $e', 'Błąd synchronizacji: $e');
      });
    }
  }

  Future<void> _leaveSession() async {
    await ref.read(crossTrackServiceProvider).leaveSession();
    if (!mounted) return;
    final s = AppStrings.of(context);
    setState(() {
      _sessionId = null;
      _statusMessage = s.t(
        'Disconnected from CrossTrack guest session.',
        'Rozłączono z sesją gościa CrossTrack.',
      );
      _errorMessage = null;
    });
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
  void dispose() {
    _joinController.dispose();
    super.dispose();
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
                            'Per-song Last-Write-Wins sync across Android, Web, and Desktop',
                            'Synchronizacja piosenek (nowsza wersja wygrywa) między Androidem, Webem i komputerem',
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
              else ...[
                // Primary: Unified Google Drive Sync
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
                                  'Google Drive Sync (Recommended)',
                                  'Synchronizacja z Dyskiem Google (zalecana)',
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
                                  'Connected · Songbook/songbook-backup-v2.json · ${_formatLastSync(s, settings.lastDriveBackupTimestamp)}',
                                  'Połączono · Songbook/songbook-backup-v2.json · ${_formatLastSync(s, settings.lastDriveBackupTimestamp)}',
                                )
                              : s.t(
                                  'Sync custom songs, playlists, and favourites permanently via your Google Drive without storing data on Songbook servers.',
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
                                'Auto-sync after edits',
                                'Auto-synchronizacja po zmianach',
                              ),
                            ),
                            subtitle: Text(
                              s.t(
                                'Debounced automatic sync across devices',
                                'Automatyczna synchronizacja między urządzeniami',
                              ),
                            ),
                            value: settings.syncBackupAutomatically,
                            onChanged: (enabled) => unawaited(
                              ref
                                  .read(libraryControllerProvider.notifier)
                                  .updateSettings(
                                    settings.copyWith(
                                      syncBackupAutomatically: enabled,
                                    ),
                                  ),
                            ),
                          ),
                        ] else
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop();
                              unawaited(context.push(AppRoutes.settings));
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
                const SizedBox(height: 8),
                // Secondary: Optional 24h Guest Code Sync (no Google account needed)
                ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                  initiallyExpanded: !_driveSignedIn || _sessionId != null,
                  title: Text(
                    s.t(
                      'Quick 24h Guest Sync (Code)',
                      'Szybka synchronizacja gościa 24h (kod)',
                    ),
                  ),
                  subtitle: Text(
                    s.t(
                      'Temporary sync without Google sign-in',
                      'Tymczasowa synchronizacja bez logowania do Google',
                    ),
                  ),
                  children: [
                    if (_sessionId != null) ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.t('Active session code', 'Kod aktywnej sesji'),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                _sessionId!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontFamily: 'RobotoMono',
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      unawaited(
                                        Clipboard.setData(
                                          ClipboardData(text: _sessionId!),
                                        ),
                                      );
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            s.t(
                                              'Session code copied',
                                              'Skopiowano kod sesji',
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.copy, size: 16),
                                    label: Text(s.t('Copy code', 'Kopiuj kod')),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      final url =
                                          'https://songbook.igrek.dev/app/#/custom-songs?crosstrack=$_sessionId';
                                      unawaited(
                                        Clipboard.setData(
                                          ClipboardData(text: url),
                                        ),
                                      );
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            s.t(
                                              'CrossTrack web link copied',
                                              'Skopiowano link CrossTrack',
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.link, size: 16),
                                    label: Text(
                                      s.t('Copy web link', 'Kopiuj link'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: busy ? null : _syncNow,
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
                                    : s.syncNowLabel,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: busy ? null : _leaveSession,
                            child: Text(s.t('Disconnect', 'Rozłącz')),
                          ),
                        ],
                      ),
                    ] else ...[
                      FilledButton.tonalIcon(
                        onPressed: busy ? null : _startSession,
                        icon: const Icon(Icons.cloud_sync_outlined),
                        label: Text(
                          s.t(
                            'Start 24h guest session',
                            'Rozpocznij sesję gościa 24h',
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _joinController,
                              decoration: InputDecoration(
                                labelText: s.t('Session code', 'Kod sesji'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              onSubmitted: (_) => unawaited(_joinSession()),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: busy ? null : _joinSession,
                            child: Text(s.t('Join', 'Dołącz')),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        s.t(
                          'Keep guest session synced while editing',
                          'Synchronizuj sesję gościa podczas edycji',
                        ),
                      ),
                      value: settings.keepCustomSongsInSync,
                      onChanged: (enabled) => unawaited(
                        ref
                            .read(libraryControllerProvider.notifier)
                            .updateSettings(
                              settings.copyWith(keepCustomSongsInSync: enabled),
                            ),
                      ),
                    ),
                  ],
                ),
              ],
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
