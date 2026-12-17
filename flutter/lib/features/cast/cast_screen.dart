import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../l10n/app_strings.dart';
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
      _maybeAutoJoinRoom(widget.roomCode!);
    }
  }

  @override
  void didUpdateWidget(covariant SongCastScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.roomCode != oldWidget.roomCode &&
        widget.roomCode != null &&
        widget.roomCode!.trim().isNotEmpty) {
      _codeController.text = widget.roomCode!.trim();
      _maybeAutoJoinRoom(widget.roomCode!);
    }
  }

  void _maybeAutoJoinRoom(String rawRoomCode) {
    final target = CastService.normalizeRoomCode(rawRoomCode);
    if (target.isEmpty) return;
    final cast = ref.read(castControllerProvider);
    if (cast.isInRoom && cast.shortId == target) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref
              .read(castControllerProvider.notifier)
              .joinRoom(target, memberName: _nameController.text),
        );
      }
    });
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
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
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
              label: Text(s.t('Leave', 'Opuść')),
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
    final s = AppStrings.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          s.t('Play together in real time', 'Grajcie razem na żywo'),
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          s.t(
            'Share your current song, transposition, scrolling, and playlist queue with friends over WebSockets.',
            'Udostępniaj znajomym bieżącą piosenkę, transpozycję, przewijanie i kolejkę playlisty na żywo.',
          ),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _nameController,
          decoration: InputDecoration(
            labelText: s.t('Your display name in room', 'Twoja nazwa w pokoju'),
            prefixIcon: const Icon(Icons.person_outline),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) =>
              ref.read(castControllerProvider.notifier).setMemberName(v),
        ),
        if (widget.roomCode != null && widget.roomCode!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              s.t(
                'Joining room #${widget.roomCode}...',
                'Dołączanie do pokoju #${widget.roomCode}...',
              ),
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
                        s.t('Start a Cast room', 'Utwórz pokój SongCast'),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  s.t(
                    'Create a 6-digit room code as Presenter and share songs or a full playlist queue.',
                    'Utwórz 6-cyfrowy kod pokoju jako Prezenter i udostępniaj piosenki lub całą playlistę.',
                  ),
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
                  label: Text(s.t('Start presenting', 'Rozpocznij prezentację')),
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
                        s.t('Join by 6-digit code', 'Dołącz przez 6-cyfrowy kod'),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  s.t(
                    'Follow along with your own preferred chord display style, font size, and instrument.',
                    'Śledź występ z własnym stylem chwytów, rozmiarem czcionki i instrumentem.',
                  ),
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
                        decoration: InputDecoration(
                          labelText: s.t('Room code', 'Kod pokoju'),
                          hintText: s.t('e.g. 809102', 'np. 809102'),
                          border: const OutlineInputBorder(),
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
                      child: Text(s.t('Join', 'Dołącz')),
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
          label: Text(s.t('Restore previous room', 'Przywróć poprzedni pokój')),
        ),
      ],
    );
  }

  Widget _buildMemberChip(
    BuildContext context,
    CastUiState cast,
    CastMember member,
  ) {
    final s = AppStrings.of(context);
    final isMe = member.publicMemberId == cast.publicMemberId;
    final youSuffix = isMe ? s.t(' (you)', ' (ty)') : '';
    final roleSuffix = member.isOwner ? s.t(' · Presenter', ' · Prezenter') : '';
    final label = '${member.name}$youSuffix$roleSuffix';
    if (cast.isPresenter && !member.isOwner) {
      return InputChip(
        avatar: const Icon(Icons.person_outline, size: 16),
        label: Text(label),
        deleteIcon: const Icon(Icons.upgrade, size: 16),
        deleteButtonTooltipMessage: s.t(
          'Promote to Presenter',
          'Przekaż rolę Prezentera',
        ),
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

  String _polishMembersConnected(int count) {
    final mod100 = count % 100;
    final mod10 = count % 10;
    if (count == 1) return '1 osoba połączona';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$count osoby połączone';
    }
    return '$count osób połączonych';
  }

  Widget _buildActiveRoom(
    BuildContext context,
    CastUiState cast,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final s = AppStrings.of(context);
    final session = cast.session;
    final song = session?.song;
    final playlist = session?.playlist;
    final memberCount = session?.members.length ?? 1;
    final roleLabel = cast.isPresenter
        ? s.t('Presenter', 'Prezenter')
        : s.t('Spectator', 'Widz');
    final statusLabel = switch (cast.status) {
      CastConnectionStatus.connected => s.t('Live', 'Na żywo'),
      CastConnectionStatus.connecting => s.t('Connecting...', 'Łączenie...'),
      CastConnectionStatus.reconnecting => s.t(
        'Reconnecting...',
        'Ponowne łączenie...',
      ),
      CastConnectionStatus.disconnected => s.t('Disconnected', 'Rozłączono'),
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
                        s.t(
                          'Room #${cast.shortId} · $roleLabel',
                          'Pokój #${cast.shortId} · $roleLabel',
                        ),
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
                  s.t(
                    '$memberCount member${memberCount == 1 ? '' : 's'} connected',
                    _polishMembersConnected(memberCount),
                  ),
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
                              subject: s.t(
                                'Join SongCast #${cast.shortId}',
                                'Dołącz do SongCast #${cast.shortId}',
                              ),
                            );
                        if (!shared) {
                          await Clipboard.setData(
                            ClipboardData(text: cast.shareRoomUrl),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  s.t(
                                    'Room link copied',
                                    'Skopiowano link do pokoju',
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.share, size: 18),
                      label: Text(s.t('Share room', 'Udostępnij pokój')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        unawaited(
                          Clipboard.setData(
                            ClipboardData(text: cast.shareRoomUrl),
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              s.t(
                                'Room link copied',
                                'Skopiowano link do pokoju',
                              ),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.link, size: 18),
                      label: Text(s.t('Copy link', 'Kopiuj link')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        unawaited(
                          Clipboard.setData(
                            ClipboardData(text: cast.shortId ?? ''),
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              s.t(
                                'Room code copied',
                                'Skopiowano kod pokoju',
                              ),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: Text(s.t('Copy code', 'Kopiuj kod')),
                    ),
                    IconButton(
                      tooltip: s.t('Refresh room state', 'Odśwież stan pokoju'),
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
                Text(
                  s.t('Now Playing', 'Teraz odtwarzane'),
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                if (song == null)
                  Text(
                    cast.isPresenter
                        ? s.t(
                            'Open any song from your catalog or attach a playlist below to start presenting.',
                            'Otwórz dowolną piosenkę z katalogu lub podepnij playlistę poniżej, aby zacząć prezentację.',
                          )
                        : s.t(
                            'Waiting for the presenter to select a song...',
                            'Oczekiwanie na wybór piosenki przez prezentera...',
                          ),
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
                      child: Text(s.openLabel),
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
                            ? s.t(
                                'Playlist Queue · ${playlist.name}',
                                'Kolejka playlisty · ${playlist.name}',
                              )
                            : s.t('Playlist Queue', 'Kolejka playlisty'),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          unawaited(showCastQueueSheet(context, ref)),
                      icon: const Icon(Icons.queue_music, size: 18),
                      label: Text(
                        cast.isPresenter
                            ? (playlist == null
                                  ? s.t('Attach playlist', 'Podepnij playlistę')
                                  : s.t('Manage', 'Zarządzaj'))
                            : s.t('View & save', 'Zobacz i zapisz'),
                      ),
                    ),
                  ],
                ),
                if (playlist != null && playlist.songs.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    s.t(
                      'Track ${playlist.currentIndex + 1} of ${playlist.songs.length}',
                      'Utwór ${playlist.currentIndex + 1} z ${playlist.songs.length}',
                    ),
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
                            label: Text(s.t('Previous', 'Poprzedni')),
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
                            label: Text(s.t('Next', 'Następny')),
                          ),
                        ],
                      ),
                    ),
                ] else
                  Text(
                    cast.isPresenter
                        ? s.t(
                            'Share a playlist so everyone sees the full setlist.',
                            'Udostępnij playlistę, aby wszyscy widzieli całą listę utworów.',
                          )
                        : s.t(
                            'No playlist shared in this room yet.',
                            'W tym pokoju nie udostępniono jeszcze playlisty.',
                          ),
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
                Text(
                  s.t('Room Chat', 'Czat pokoju'),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                if (session == null || session.chatMessages.isEmpty)
                  Text(
                    s.t('No messages yet.', 'Brak wiadomości.'),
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
                        decoration: InputDecoration(
                          hintText: s.t(
                            'Send a message to the room...',
                            'Napisz wiadomość w pokoju...',
                          ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _sendChat(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: s.t('Send message', 'Wyślij wiadomość'),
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
