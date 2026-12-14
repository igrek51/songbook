import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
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
      final summary = result == null
          ? 'Sync already in progress.'
          : result.upToDate
          ? 'Already up to date (${result.customSongsCount} songs).'
          : 'Google Drive synced (${result.customSongsCount} songs · '
                '${result.pulled ? 'pulled' : ''}'
                '${result.pulled && result.pushed ? ' & ' : ''}'
                '${result.pushed ? 'pushed' : ''}).';
      setState(() {
        _syncing = false;
        _statusMessage = summary;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _errorMessage = 'Google Drive sync failed: $e';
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
      setState(() {
        _sessionId = id;
        _syncing = false;
        _statusMessage =
            'Session active · pulled ${result.pulledCount}, pushed ${result.pushedCount}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _errorMessage = 'Could not start CrossTrack session: $e';
      });
    }
  }

  Future<void> _joinSession() async {
    final code = _joinController.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _syncing = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final service = ref.read(crossTrackServiceProvider);
      await service.joinSession(code);
      final result = await service.syncNow(explicitSessionId: code);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      _joinController.clear();
      setState(() {
        _sessionId = code;
        _syncing = false;
        _statusMessage =
            'Joined & synced · pulled ${result.pulledCount}, pushed ${result.pushedCount}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _errorMessage = 'Could not join session: $e';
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
      final result = await ref.read(crossTrackServiceProvider).syncNow();
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _statusMessage =
            'Synced · pulled ${result.pulledCount}, pushed ${result.pushedCount}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _errorMessage = 'Sync failed: $e';
      });
    }
  }

  Future<void> _leaveSession() async {
    await ref.read(crossTrackServiceProvider).leaveSession();
    if (!mounted) return;
    setState(() {
      _sessionId = null;
      _statusMessage = 'Disconnected from CrossTrack guest session.';
      _errorMessage = null;
    });
  }

  String _formatLastSync(int ms) {
    if (ms <= 0) return 'Not synced yet';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Last sync: ${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  void dispose() {
    _joinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                        Text('CrossTrack Sync', style: theme.textTheme.titleLarge),
                        Text(
                          'Per-song Last-Write-Wins sync across Android, Web, and Desktop',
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
                                'Google Drive Sync (Recommended)',
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _driveSignedIn
                              ? 'Connected · Songbook/songbook-backup-v2.json · ${_formatLastSync(settings.lastDriveBackupTimestamp)}'
                              : 'Sync custom songs, playlists, and favourites permanently via your Google Drive without storing data on Songbook servers.',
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
                              busy ? 'Syncing...' : 'Sync with Google Drive now',
                            ),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text('Auto-sync after edits'),
                            subtitle: const Text(
                              'Debounced automatic sync across devices',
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
                            label: const Text('Connect Google Drive in Settings'),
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
                  title: const Text('Quick 24h Guest Sync (Code)'),
                  subtitle: const Text(
                    'Temporary sync without Google sign-in',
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
                                'Active session code',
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
                                        const SnackBar(
                                          content: Text('Session code copied'),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.copy, size: 16),
                                    label: const Text('Copy code'),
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
                                        const SnackBar(
                                          content: Text(
                                            'CrossTrack web link copied',
                                          ),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.link, size: 16),
                                    label: const Text('Copy web link'),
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
                              label: Text(busy ? 'Syncing...' : 'Sync now'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: busy ? null : _leaveSession,
                            child: const Text('Disconnect'),
                          ),
                        ],
                      ),
                    ] else ...[
                      FilledButton.tonalIcon(
                        onPressed: busy ? null : _startSession,
                        icon: const Icon(Icons.cloud_sync_outlined),
                        label: const Text('Start 24h guest session'),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _joinController,
                              decoration: const InputDecoration(
                                labelText: 'Session code',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onSubmitted: (_) => unawaited(_joinSession()),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: busy ? null : _joinSession,
                            child: const Text('Join'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Keep guest session synced while editing'),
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
