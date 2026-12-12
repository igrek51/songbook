import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/library_controller.dart';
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
    if (!mounted) return;
    setState(() {
      _sessionId = id;
      _loading = false;
    });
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
      _statusMessage = 'Disconnected from CrossTrack session.';
      _errorMessage = null;
    });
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
    final settings = ref.watch(
      libraryControllerProvider.select((s) => s.settings),
    );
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
                        Text('CrossTrack', style: theme.textTheme.titleLarge),
                        Text(
                          'Temporary 24-hour sync for editing custom songs across devices',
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
              else if (_sessionId != null) ...[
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
                                  Clipboard.setData(ClipboardData(text: url)),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('CrossTrack web link copied'),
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
                        onPressed: _syncing ? null : _syncNow,
                        icon: _syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync),
                        label: Text(_syncing ? 'Syncing...' : 'Sync now'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _syncing ? null : _leaveSession,
                      child: const Text('Disconnect'),
                    ),
                  ],
                ),
              ] else ...[
                FilledButton.icon(
                  onPressed: _syncing ? null : _startSession,
                  icon: _syncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_sync_outlined),
                  label: const Text('Start CrossTrack session'),
                ),
                const SizedBox(height: 14),
                Text(
                  'Or join an existing session from another device:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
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
                      onPressed: _syncing ? null : _joinSession,
                      child: const Text('Join'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Keep synced while editing'),
                subtitle: const Text(
                  'Automatically reconcile edits with Last-Write-Wins',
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
              if (_statusMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _statusMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              if (_errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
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
