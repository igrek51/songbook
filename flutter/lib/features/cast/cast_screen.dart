import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../platform/platform_bridge.dart';
import '../account/account_service.dart';
import 'cast_controller.dart';
import 'cast_models.dart';
import 'cast_preview_bar.dart';
import 'cast_service.dart';

/// SongCast v2 Hub Screen:
/// - Disconnected: Two prominent cards ("Start a Cast room" / "Join by 6-digit code")
/// - Connected: Live room dashboard with room link copy, Now Playing card,
///   attached shared playlist queue, spectator/presenter controls, and chat.
class SongCastScreen extends ConsumerStatefulWidget {
  const SongCastScreen({super.key, this.roomCode});

  final String? roomCode;

  @override
  ConsumerState<SongCastScreen> createState() => _SongCastScreenState();
}

class _SongCastScreenState extends ConsumerState<SongCastScreen> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _chatController = TextEditingController();
  bool _autoJoinTriggered = false;
  String? _lastAutoOpenedSongKey;

  @override
  void initState() {
    super.initState();
    final initialName = ref.read(castControllerProvider).memberName;
    _nameController.text = initialName;
    if (widget.roomCode != null && widget.roomCode!.trim().isNotEmpty) {
      _codeController.text = widget.roomCode!.trim();
    }
    unawaited(_loadAccountDisplayName(initialName));
  }

  Future<void> _loadAccountDisplayName(String defaultRandomName) async {
    try {
      final account = await ref.read(accountServiceProvider).getMe();
      final nick = account.displayName.trim();
      if (!mounted || nick.isEmpty) return;
      if (_nameController.text == defaultRandomName) {
        _nameController.text = nick;
        ref.read(castControllerProvider.notifier).setMemberName(nick);
      }
    } catch (_) {
      // Offline or unconfigured account - keep friendly animal name.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_autoJoinTriggered &&
        widget.roomCode != null &&
        widget.roomCode!.trim().isNotEmpty) {
      _autoJoinTriggered = true;
      final cast = ref.read(castControllerProvider);
      if (!cast.isInRoom) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(
              ref
                  .read(castControllerProvider.notifier)
                  .joinRoom(widget.roomCode!, memberName: _nameController.text),
            );
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    _chatController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CastUiState>(castControllerProvider, (prev, next) {
      if (!next.isInRoom) {
        _lastAutoOpenedSongKey = null;
        return;
      }
      final song = next.session?.song;
      if (next.isSpectator && next.autoOpenSong && song != null) {
        final songKey = '${next.shortId}:${song.id}:${song.title}';
        if (_lastAutoOpenedSongKey != songKey) {
          _lastAutoOpenedSongKey = songKey;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                (ModalRoute.of(context)?.isCurrent ?? false)) {
              unawaited(context.push('${AppRoutes.song}/cast/live'));
            }
          });
        }
      }
    });

    final cast = ref.watch(castControllerProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: 'Back to Songbook',
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(
          cast.isInRoom ? 'SongCast · #${cast.shortId}' : 'SongCast',
        ),
        actions: [
          if (cast.isInRoom)
            TextButton.icon(
              onPressed: () =>
                  unawaited(ref.read(castControllerProvider.notifier).leaveRoom()),
              icon: const Icon(Icons.logout, size: 18),
              label: const Text('Leave'),
            ),
        ],
      ),
      body: cast.isInRoom
          ? _buildActiveRoom(context, cast, theme, colorScheme)
          : _buildLobbyHub(context, cast, theme, colorScheme),
    );
  }

  Widget _buildLobbyHub(
    BuildContext context,
    CastUiState cast,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Play together in real time',
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          'Share your current song, transposition, scrolling, and playlist queue with friends over WebSockets.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _nameController,
          decoration: const InputDecoration(
            labelText: 'Your display name in room',
            prefixIcon: Icon(Icons.person_outline),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) =>
              ref.read(castControllerProvider.notifier).setMemberName(v),
        ),
        if (widget.roomCode != null && widget.roomCode!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Joining room #${widget.roomCode}...',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colorScheme.primary,
              ),
            ),
          ),
        if (cast.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              cast.error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: 16),
        // Card 1: Start a Cast room
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cast_connected, color: colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Start a Cast room',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Create a 6-digit room code as Presenter and share songs or a full playlist queue.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: cast.isBusy
                      ? null
                      : () => unawaited(
                          ref
                              .read(castControllerProvider.notifier)
                              .createRoom(memberName: _nameController.text),
                        ),
                  icon: cast.isBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow),
                  label: const Text('Start presenting'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Card 2: Join by 6-digit code
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.groups_outlined, color: colorScheme.secondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Join by 6-digit code',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Follow along with your own preferred chord display style, font size, and instrument.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _codeController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Room code',
                          hintText: 'e.g. 809102',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => unawaited(
                          ref
                              .read(castControllerProvider.notifier)
                              .joinRoom(
                                _codeController.text,
                                memberName: _nameController.text,
                              ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.tonal(
                      onPressed: cast.isBusy
                          ? null
                          : () => unawaited(
                              ref
                                  .read(castControllerProvider.notifier)
                                  .joinRoom(
                                    _codeController.text,
                                    memberName: _nameController.text,
                                  ),
                            ),
                      child: const Text('Join'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: cast.isBusy
              ? null
              : () => unawaited(
                  ref
                      .read(castControllerProvider.notifier)
                      .rejoinPreviousRoom(),
                ),
          icon: const Icon(Icons.restore, size: 18),
          label: const Text('Restore previous room'),
        ),
      ],
    );
  }

  Widget _buildMemberChip(
    BuildContext context,
    CastUiState cast,
    CastMember member,
  ) {
    final isMe = member.publicMemberId == cast.publicMemberId;
    final label =
        '${member.name}${isMe ? ' (you)' : ''}${member.isOwner ? ' · Presenter' : ''}';
    if (cast.isPresenter && !member.isOwner) {
      return InputChip(
        avatar: const Icon(Icons.person_outline, size: 16),
        label: Text(label),
        deleteIcon: const Icon(Icons.upgrade, size: 16),
        deleteButtonTooltipMessage: 'Promote to Presenter',
        onDeleted: () => unawaited(
          ref
              .read(castControllerProvider.notifier)
              .promoteMember(member.publicMemberId),
        ),
        visualDensity: VisualDensity.compact,
      );
    }
    return Chip(
      avatar: Icon(
        member.isOwner ? Icons.cast_for_education : Icons.person_outline,
        size: 16,
      ),
      label: Text(label),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildActiveRoom(
    BuildContext context,
    CastUiState cast,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final session = cast.session;
    final song = session?.song;
    final playlist = session?.playlist;
    final statusLabel = switch (cast.status) {
      CastConnectionStatus.connected => 'Live',
      CastConnectionStatus.connecting => 'Connecting...',
      CastConnectionStatus.reconnecting => 'Reconnecting...',
      CastConnectionStatus.disconnected => 'Disconnected',
    };

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Active Room Banner
        Card(
          color: colorScheme.primaryContainer.withValues(alpha: 0.35),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cast_connected, color: colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Room #${cast.shortId} · ${cast.isPresenter ? 'Presenter' : 'Spectator'}',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Chip(
                      label: Text(statusLabel),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${session?.members.length ?? 1} member${(session?.members.length ?? 1) == 1 ? '' : 's'} connected',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (session != null && session.members.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final member in session.members)
                        _buildMemberChip(context, cast, member),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final shared = await ref
                            .read(platformBridgeProvider)
                            .shareText(
                              text: cast.shareRoomUrl,
                              subject: 'Join SongCast #${cast.shortId}',
                            );
                        if (!shared) {
                          await Clipboard.setData(
                            ClipboardData(text: cast.shareRoomUrl),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Room link copied')),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.share, size: 18),
                      label: const Text('Share room'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        unawaited(
                          Clipboard.setData(
                            ClipboardData(text: cast.shareRoomUrl),
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Room link copied')),
                        );
                      },
                      icon: const Icon(Icons.link, size: 18),
                      label: const Text('Copy link'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        unawaited(
                          Clipboard.setData(
                            ClipboardData(text: cast.shortId ?? ''),
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Room code copied')),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy code'),
                    ),
                    IconButton(
                      tooltip: 'Refresh room state',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => unawaited(
                        ref
                            .read(castControllerProvider.notifier)
                            .refreshSession(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Now Playing card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Now Playing', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                if (song == null)
                  Text(
                    cast.isPresenter
                        ? 'Open any song from your catalog or attach a playlist below to start presenting.'
                        : 'Waiting for the presenter to select a song...',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.music_note, color: colorScheme.primary),
                    title: Text(song.title),
                    subtitle: song.artist != null && song.artist!.isNotEmpty
                        ? Text(song.artist!)
                        : null,
                    trailing: FilledButton(
                      onPressed: () => unawaited(
                        context.push('${AppRoutes.song}/cast/live'),
                      ),
                      child: const Text('Open'),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Shared Playlist Queue card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        playlist != null
                            ? 'Playlist Queue · ${playlist.name}'
                            : 'Playlist Queue',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          unawaited(showCastQueueSheet(context, ref)),
                      icon: const Icon(Icons.queue_music, size: 18),
                      label: Text(
                        cast.isPresenter
                            ? (playlist == null ? 'Attach playlist' : 'Manage')
                            : 'View & save',
                      ),
                    ),
                  ],
                ),
                if (playlist != null && playlist.songs.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Track ${playlist.currentIndex + 1} of ${playlist.songs.length}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (cast.isPresenter)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: playlist.hasPrevious
                                ? () => unawaited(
                                    ref
                                        .read(castControllerProvider.notifier)
                                        .previousTrack(),
                                  )
                                : null,
                            icon: const Icon(Icons.skip_previous, size: 18),
                            label: const Text('Previous'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: playlist.hasNext
                                ? () => unawaited(
                                    ref
                                        .read(castControllerProvider.notifier)
                                        .nextTrack(),
                                  )
                                : null,
                            icon: const Icon(Icons.skip_next, size: 18),
                            label: const Text('Next'),
                          ),
                        ],
                      ),
                    ),
                ] else
                  Text(
                    cast.isPresenter
                        ? 'Share a playlist so everyone sees the full setlist.'
                        : 'No playlist shared in this room yet.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Chat card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Room Chat', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                if (session == null || session.chatMessages.isEmpty)
                  Text(
                    'No messages yet.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  for (final msg in session.chatMessages.reversed.take(5))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${msg.author}: ',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            TextSpan(text: msg.text),
                          ],
                        ),
                      ),
                    ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _chatController,
                        decoration: const InputDecoration(
                          hintText: 'Send a message to the room...',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _sendChat(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Send message',
                      icon: const Icon(Icons.send),
                      onPressed: _sendChat,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _sendChat() {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    _chatController.clear();
    unawaited(ref.read(castControllerProvider.notifier).sendChat(text));
  }
}
