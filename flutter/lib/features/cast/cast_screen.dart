import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/storage/storage_providers.dart';
import '../../l10n/app_strings.dart';
import '../account/account_service.dart';
import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../shares/qr_code_dialog.dart';
import 'cast_controller.dart';
import 'cast_models.dart';
import 'cast_preview_bar.dart';
import 'cast_service.dart';

export 'cast_controller.dart' show kLastCastRoomKvKey;

/// SongCast v2 Hub Screen:
/// - Disconnected: Prominent cards ("Restore room" when available,
///   "Start a SongCast room", and "Join by 6-digit code")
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
  final ScrollController _chatScrollController = ScrollController();
  bool _autoJoinTriggered = false;
  String? _lastAutoOpenedSongKey;
  String? _previousRoomCode;
  int _lastRenderedChatCount = 0;

  @override
  void initState() {
    super.initState();
    final cast = ref.read(castControllerProvider);
    final initialName = cast.memberName;
    _nameController.text = initialName;
    if (widget.roomCode != null && widget.roomCode!.trim().isNotEmpty) {
      _codeController.text = widget.roomCode!.trim();
    }
    if (cast.isInRoom && cast.shortId != null && cast.shortId!.isNotEmpty) {
      _previousRoomCode = cast.shortId;
      _lastAutoOpenedSongKey = _songKeyFor(cast);
      unawaited(_persistLastRoomCode(cast.shortId!));
    } else {
      unawaited(_loadPreviousRoomCode());
    }
    unawaited(_loadAccountDisplayName(initialName));
  }

  Future<void> _loadPreviousRoomCode() async {
    try {
      final stored = await ref
          .read(secureKvStoreProvider)
          .read(kLastCastRoomKvKey);
      final clean = stored?.trim() ?? '';
      if (!mounted || clean.isEmpty) return;
      setState(() => _previousRoomCode = clean);
    } catch (_) {}
  }

  Future<void> _persistLastRoomCode(String shortId) async {
    try {
      await ref.read(secureKvStoreProvider).write(kLastCastRoomKvKey, shortId);
    } catch (_) {}
  }

  Future<void> _clearLastRoomCode() async {
    try {
      await ref.read(secureKvStoreProvider).delete(kLastCastRoomKvKey);
    } catch (_) {}
  }

  Future<void> _loadAccountDisplayName(String defaultRandomName) async {
    final kv = ref.read(secureKvStoreProvider);
    var resolved = '';
    try {
      final cached = (await kv.read(kDeviceNicknameKvKey))?.trim() ?? '';
      if (cached.isNotEmpty) {
        resolved = cached;
      }
    } catch (_) {}
    try {
      final account = await ref.read(accountServiceProvider).getMe();
      final nick = account.displayName.trim();
      if (nick.isNotEmpty) {
        resolved = nick;
        try {
          await kv.write(kDeviceNicknameKvKey, nick);
        } catch (_) {}
      }
    } catch (_) {
      // Offline or unconfigured account - keep cached or friendly animal name.
    }
    if (!mounted || resolved.isEmpty) return;
    if (_nameController.text == defaultRandomName) {
      _nameController.text = resolved;
      ref.read(castControllerProvider.notifier).setMemberName(resolved);
    }
  }

  void _regenerateDisplayName() {
    final next = CastService.generateFriendlyName(
      avoid: _nameController.text.trim(),
    );
    _nameController.text = next;
    ref.read(castControllerProvider.notifier).setMemberName(next);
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
    _chatScrollController.dispose();
    super.dispose();
  }

  void _scrollChatToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_chatScrollController.hasClients) return;
      final target = _chatScrollController.position.maxScrollExtent;
      if (animate && _chatScrollController.position.pixels < target) {
        unawaited(
          _chatScrollController.animateTo(
            target,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          ),
        );
      } else {
        _chatScrollController.jumpTo(target);
      }
    });
  }

  SongListItem? _resolveLastOpenedSong(LibraryState library) {
    for (final entry in library.history) {
      final resolved = library.resolveRef(entry.songRef);
      if (resolved != null) return resolved;
    }
    return null;
  }

  Future<void> _openAndShareSong(SongListItem item) async {
    var transposition = 0;
    try {
      final settings = ref.read(libraryControllerProvider).settings;
      if (settings.restoreTransposition) {
        final tweak = await ref.read(userDataStoreProvider).getTweak(item.ref);
        if (tweak?.transposition != null) {
          transposition = tweak!.transposition;
        }
      }
    } catch (_) {}
    await ref
        .read(castControllerProvider.notifier)
        .presentSongItem(item, transposition: transposition);
    if (!mounted) return;
    if (ref.read(castControllerProvider).session?.song != null) {
      unawaited(context.push('${AppRoutes.song}/cast/live'));
    }
  }

  static String? _songKeyFor(CastUiState cast) {
    final song = cast.session?.song;
    if (!cast.isInRoom || song == null) return null;
    return '${cast.shortId}:${song.id}:${song.title}';
  }

  static String _formatDisplayRoomCode(String shortId) {
    final clean = shortId.trim();
    if (clean.length == 6) {
      return '#${clean.substring(0, 3)} ${clean.substring(3)}';
    }
    return '#$clean';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CastUiState>(castControllerProvider, (prev, next) {
      if (!next.isInRoom) {
        _lastAutoOpenedSongKey = null;
        _lastRenderedChatCount = 0;
        if (prev?.isInRoom == true &&
            (next.error != null ||
                next.explicitLeaveSeq != prev?.explicitLeaveSeq)) {
          unawaited(_clearLastRoomCode());
          if (mounted && _previousRoomCode != null) {
            setState(() => _previousRoomCode = null);
          }
        }
        return;
      }
      final shortId = next.shortId;
      if (shortId != null &&
          shortId.isNotEmpty &&
          shortId != _previousRoomCode) {
        unawaited(_persistLastRoomCode(shortId));
        if (mounted) {
          setState(() => _previousRoomCode = shortId);
        }
      }
      final nextSongKey = _songKeyFor(next);
      final prevSongKey = prev == null ? null : _songKeyFor(prev);
      final justJoinedRoom = prev?.isInRoom != true && next.isInRoom;
      if (justJoinedRoom) {
        // Stay on the SongCast Hub when joining or restoring a room; only
        // auto-open when the presenter selects a new song afterwards.
        _lastAutoOpenedSongKey = nextSongKey;
        return;
      }
      final songChanged = nextSongKey != prevSongKey;
      if (next.isSpectator &&
          next.autoOpenSong &&
          nextSongKey != null &&
          songChanged) {
        if (_lastAutoOpenedSongKey != nextSongKey) {
          _lastAutoOpenedSongKey = nextSongKey;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
              unawaited(context.push('${AppRoutes.song}/cast/live'));
            }
          });
        }
      } else if (nextSongKey == null) {
        _lastAutoOpenedSongKey = null;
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
              onPressed: () => unawaited(_confirmLeaveRoom()),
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

  Future<void> _confirmLeaveRoom() async {
    final cast = ref.read(castControllerProvider);
    if (!cast.isInRoom) return;
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          s.t('Leave SongCast room?', 'Opuścić pokój SongCast?'),
        ),
        content: Text(
          cast.shortId != null
              ? s.t(
                  'Leave room #${cast.shortId}? To stay connected, simply switch to another screen.',
                  'Opuścić pokój #${cast.shortId}? Aby pozostać w pokoju, po prostu przełącz się na inny ekran.',
                )
              : s.t(
                  'Leave this SongCast room? To stay connected, simply switch to another screen.',
                  'Opuścić ten pokój SongCast? Aby pozostać w pokoju, po prostu przełącz się na inny ekran.',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.t('Leave', 'Opuść')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(castControllerProvider.notifier).leaveRoom();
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
          s.t('Play together in real time', 'Prezentuj piosenki na żywo'),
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
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey<String>('cast_display_name_field'),
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: s.t(
                    'Your display name in room',
                    'Twoja nazwa w pokoju',
                  ),
                  prefixIcon: const Icon(Icons.person_outline),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) =>
                    ref.read(castControllerProvider.notifier).setMemberName(v),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              key: const ValueKey<String>('cast_reset_name_btn'),
              tooltip: s.t('Generate random name', 'Wygeneruj losową nazwę'),
              icon: const Icon(Icons.refresh),
              onPressed: _regenerateDisplayName,
            ),
          ],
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
        // Card 0 (when available): Restore previous room
        if (_previousRoomCode != null && _previousRoomCode!.isNotEmpty) ...[
          Card(
            key: const ValueKey<String>('cast_restore_room_card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.restore, color: colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          s.t(
                            'Restore room #$_previousRoomCode',
                            'Przywróć pokój #$_previousRoomCode',
                          ),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.t(
                      'Reconnect to your recent SongCast session right where you left off.',
                      'Wróć do ostatniego pokoju SongCast dokładnie tam, gdzie skończyłeś.',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey<String>('cast_restore_room_btn'),
                    onPressed: cast.isBusy
                        ? null
                        : () async {
                            final ok = await ref
                                .read(castControllerProvider.notifier)
                                .rejoinPreviousRoom();
                            if (!ok) {
                              await _clearLastRoomCode();
                              if (mounted) {
                                setState(() => _previousRoomCode = null);
                              }
                            }
                          },
                    icon: cast.isBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.restore),
                    label: Text(s.t('Restore room', 'Przywróć pokój')),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        // Card 1: Start a SongCast room
        Card(
          key: const ValueKey<String>('cast_start_room_card'),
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
                        s.t('Start a SongCast room', 'Utwórz pokój SongCast'),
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
                    'Śledź występ z własnym stylem akordów, rozmiarem czcionki i instrumentem.',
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
      ],
    );
  }

  Future<void> _confirmPromoteMember(CastMember member) async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          s.t('Promote to Presenter?', 'Awansować na Prezentera?'),
        ),
        content: Text(
          s.t(
            'Promote "${member.name}" to Presenter? They will also be able to control songs and scrolling, while you remain a Presenter.',
            'Awansować użytkownika "${member.name}" na Prezentera? Będzie mógł również sterować piosenkami i przewijaniem, a Ty pozostaniesz Prezenterem.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.t('Promote', 'Awansuj')),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref
          .read(castControllerProvider.notifier)
          .promoteMember(member.publicMemberId);
    }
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
          'Awansuj na Prezentera',
        ),
        onDeleted: () => unawaited(_confirmPromoteMember(member)),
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
                if (cast.shortId != null && cast.shortId!.isNotEmpty) ...[
                  Tooltip(
                    message: s.t(
                      'Tap to copy room code',
                      'Dotknij, aby skopiować kod pokoju',
                    ),
                    child: Material(
                      color: colorScheme.surface.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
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
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _formatDisplayRoomCode(cast.shortId!),
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontFamily: 'RobotoMono',
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Icon(
                                Icons.copy,
                                size: 18,
                                color: colorScheme.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () async {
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
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: Text(s.t('Copy link', 'Kopiuj link')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(
                        showQrCodeDialog(
                          context,
                          title: s.t(
                            'Join SongCast #${cast.shortId}',
                            'Dołącz do SongCast #${cast.shortId}',
                          ),
                          data: cast.shareRoomUrl,
                          subtitle: s.t(
                            'Scan with a phone camera to join this live room.',
                            'Zeskanuj aparatem telefonu, aby dołączyć do pokoju na żywo.',
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.qr_code_2, size: 18),
                      label: Text(s.t('QR code', 'Kod QR')),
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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.t('Now Playing', 'Teraz odtwarzane'),
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    if (cast.isPresenter && song != null)
                      TextButton.icon(
                        key: const ValueKey<String>('cast_clear_song_btn'),
                        onPressed: () => unawaited(
                          ref
                              .read(castControllerProvider.notifier)
                              .clearPresentedSong(),
                        ),
                        icon: const Icon(Icons.clear, size: 18),
                        label: Text(s.t('Clear', 'Wyczyść')),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (song == null) ...[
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
                  ),
                  if (cast.isPresenter)
                    Builder(
                      builder: (context) {
                        final lastOpenedSong = _resolveLastOpenedSong(
                          ref.watch(libraryControllerProvider),
                        );
                        if (lastOpenedSong == null) {
                          return const SizedBox.shrink();
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 12),
                            const Divider(height: 1),
                            const SizedBox(height: 10),
                            Text(
                              s.t('Recently opened', 'Ostatnio otwarta'),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            ListTile(
                              key: const ValueKey<String>(
                                'cast_last_opened_song_tile',
                              ),
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                Icons.history,
                                color: colorScheme.primary,
                              ),
                              title: Text(
                                lastOpenedSong.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: lastOpenedSong.artistDisplay.isNotEmpty
                                  ? Text(
                                      lastOpenedSong.artistDisplay,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  : null,
                              trailing: FilledButton.icon(
                                key: const ValueKey<String>(
                                  'cast_share_last_song_btn',
                                ),
                                onPressed: () => unawaited(
                                  _openAndShareSong(lastOpenedSong),
                                ),
                                icon: const Icon(
                                  Icons.cast_connected,
                                  size: 18,
                                ),
                                label: Text(
                                  s.t('Open & share', 'Otwórz i udostępnij'),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                ] else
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
                    if (cast.isPresenter && playlist != null)
                      TextButton.icon(
                        key: const ValueKey<String>('cast_clear_playlist_btn'),
                        onPressed: () => unawaited(
                          ref
                              .read(castControllerProvider.notifier)
                              .clearPlaylist(),
                        ),
                        icon: const Icon(Icons.clear, size: 18),
                        label: Text(s.t('Clear', 'Wyczyść')),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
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
                  _buildChronologicalChatList(session.chatMessages),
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

  Widget _buildChronologicalChatList(List<CastChatMessage> messages) {
    if (messages.length != _lastRenderedChatCount) {
      final shouldAnimate = _lastRenderedChatCount > 0;
      _lastRenderedChatCount = messages.length;
      _scrollChatToBottom(animate: shouldAnimate);
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 220),
      child: Scrollbar(
        controller: _chatScrollController,
        thumbVisibility: messages.length > 4,
        child: ListView.builder(
          controller: _chatScrollController,
          shrinkWrap: true,
          itemCount: messages.length,
          itemBuilder: (context, index) {
            final msg = messages[index];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${msg.author}: ',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(text: msg.text),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _sendChat() {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    _chatController.clear();
    unawaited(ref.read(castControllerProvider.notifier).sendChat(text));
  }
}
