import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/api/api_exception.dart';
import '../../core/models/models.dart';
import '../../core/storage/storage_providers.dart';
import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../settings/app_rating_sheet.dart';
import 'cast_models.dart';
import 'cast_service.dart';

/// KV key persisting the most recently joined SongCast room code so the lobby
/// only offers "Restore room #..." when a previous room exists.
const String kLastCastRoomKvKey = 'songcast_last_room_code';

/// Returns the number of visible slide lines (1, 2, 4, or 8) for Slides cast
/// modes, or `0` for non-slides scroll modes.
int slideLineCountForMode(CastScrollControl mode) {
  return switch (mode) {
    CastScrollControl.slides1 => 1,
    CastScrollControl.slides2 => 2,
    CastScrollControl.slides4 => 4,
    CastScrollControl.slides8 => 8,
    CastScrollControl.none || CastScrollControl.shareScroll => 0,
  };
}

enum CastRoomEventKind {
  rejoined,
  chatMessage,
  memberJoined,
  memberLeft,
  songPresented,
  presenterPromoted,
}

@immutable
class CastRoomEvent {
  const CastRoomEvent({
    required this.id,
    required this.kind,
    this.memberName = '',
    this.text = '',
    this.songTitle = '',
    this.isSelf = false,
  });

  final int id;
  final CastRoomEventKind kind;
  final String memberName;
  final String text;
  final String songTitle;
  final bool isSelf;
}

@immutable
class CastErrorEvent {
  const CastErrorEvent({
    required this.id,
    required this.error,
    this.contextMessage,
  });

  final int id;
  final Object error;
  final String? contextMessage;
}

@immutable
class CastUiState {
  const CastUiState({
    this.status = CastConnectionStatus.disconnected,
    this.shortId,
    this.publicMemberId,
    this.memberName = '',
    this.session,
    this.isBusy = false,
    this.error,
    this.autoOpenSong = true,
    this.followScroll = true,
    this.followTransposition = true,
    this.showChords = true,
    this.scrollMode = CastScrollControl.shareScroll,
    this.reconnectAttempts = 0,
    this.latestEvent,
    this.latestErrorEvent,
    this.explicitLeaveSeq = 0,
  });

  final CastConnectionStatus status;
  final String? shortId;
  final String? publicMemberId;
  final String memberName;
  final CastSession? session;
  final bool isBusy;
  final String? error;
  final bool autoOpenSong;
  final bool followScroll;
  final bool followTransposition;
  final bool showChords;
  final CastScrollControl scrollMode;
  final int reconnectAttempts;
  final CastRoomEvent? latestEvent;
  final CastErrorEvent? latestErrorEvent;
  final int explicitLeaveSeq;

  bool get isInRoom => shortId != null && shortId!.isNotEmpty;
  bool get isPresenter =>
      session != null &&
      publicMemberId != null &&
      session!.isOwner(publicMemberId!);
  bool get isSpectator => isInRoom && !isPresenter;

  String get shareRoomUrl =>
      shortId != null ? 'https://songbook.igrek.dev/c/$shortId' : '';

  CastUiState copyWith({
    CastConnectionStatus? status,
    String? shortId,
    bool clearRoom = false,
    String? publicMemberId,
    String? memberName,
    CastSession? session,
    bool clearSession = false,
    bool? isBusy,
    String? error,
    bool clearError = false,
    bool? autoOpenSong,
    bool? followScroll,
    bool? followTransposition,
    bool? showChords,
    CastScrollControl? scrollMode,
    int? reconnectAttempts,
    CastRoomEvent? latestEvent,
    bool clearLatestEvent = false,
    CastErrorEvent? latestErrorEvent,
    bool clearLatestErrorEvent = false,
    int? explicitLeaveSeq,
  }) {
    return CastUiState(
      status: status ?? this.status,
      shortId: clearRoom ? null : (shortId ?? this.shortId),
      publicMemberId: clearRoom
          ? null
          : (publicMemberId ?? this.publicMemberId),
      memberName: memberName ?? this.memberName,
      session: clearSession || clearRoom ? null : (session ?? this.session),
      isBusy: isBusy ?? this.isBusy,
      error: clearError ? null : (error ?? this.error),
      autoOpenSong: autoOpenSong ?? this.autoOpenSong,
      followScroll: followScroll ?? this.followScroll,
      followTransposition: followTransposition ?? this.followTransposition,
      showChords: showChords ?? this.showChords,
      scrollMode: scrollMode ?? this.scrollMode,
      reconnectAttempts: reconnectAttempts ?? this.reconnectAttempts,
      latestEvent: clearLatestEvent || clearRoom
          ? null
          : (latestEvent ?? this.latestEvent),
      latestErrorEvent: clearLatestErrorEvent
          ? null
          : (latestErrorEvent ?? this.latestErrorEvent),
      explicitLeaveSeq: explicitLeaveSeq ?? this.explicitLeaveSeq,
    );
  }
}

/// Manages active SongCast v2 room lifecycle, resilient raw WebSocket stream
/// (exponential backoff + 25s heartbeat watchdog + authoritative resync),
/// presenter mutations, spectator follow toggles, and shared playlist queue.
class CastController extends Notifier<CastUiState> {
  static const _uuid = Uuid();
  static const List<Duration> _reconnectBackoff = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
  ];

  /// Overridable in tests for fast heartbeat watchdog verification.
  Duration heartbeatTimeout = const Duration(seconds: 25);

  /// Consecutive automatic refresh failures allowed before surfacing a snackbar.
  static const int maxSilentReconnectFailures = 3;

  /// Background/idle duration after which a supposedly connected WS is restarted on resume.
  static const Duration staleSocketAfterResume = Duration(seconds: 10);

  /// Overridable in tests for deterministic resume/staleness checks.
  DateTime Function() clock = DateTime.now;

  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _wsSub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  Timer? _scrollThrottleTimer;
  CastScroll? _pendingScroll;
  AppLifecycleListener? _lifecycleListener;
  bool _refreshInFlight = false;
  bool _refreshQueued = false;
  bool _refreshQueuedSilent = true;
  bool _disposed = false;
  int _joinGeneration = 0;
  final List<String> _pendingLocalChatTexts = <String>[];
  int _eventSeq = 0;
  int _errorSeq = 0;
  DateTime? _lastWsActivityAt;
  DateTime? _backgroundedAt;
  int _consecutiveRefreshFailures = 0;
  bool _reportedReconnectError = false;

  void _resetReconnectTracking() {
    _lastWsActivityAt = null;
    _backgroundedAt = null;
    _consecutiveRefreshFailures = 0;
    _reportedReconnectError = false;
    _refreshQueuedSilent = true;
  }

  /// Marks the app/tab as backgrounded (phone locked or browser tab hidden).
  @visibleForTesting
  void handleAppBackgrounded() {
    if (_disposed) return;
    _backgroundedAt ??= clock();
  }

  /// Quietly reconciles room state and restarts stale/disconnected WebSockets
  /// when the app/tab returns to the foreground.
  @visibleForTesting
  void handleAppResumed() {
    if (_disposed || !state.isInRoom || state.shortId == null) return;
    final now = clock();
    final wasBackgroundedLong =
        _backgroundedAt != null &&
        now.difference(_backgroundedAt!) >= staleSocketAfterResume;
    final lastActivity = _lastWsActivityAt;
    final wsStale =
        lastActivity == null ||
        now.difference(lastActivity) >= staleSocketAfterResume;
    _backgroundedAt = null;
    unawaited(refreshSession(silentOnTransientError: true));
    if (state.status != CastConnectionStatus.connected ||
        wasBackgroundedLong ||
        wsStale) {
      _connectWebSocket(state.shortId!);
    }
  }

  static String _shortErrorText(Object error) {
    if (error is ApiException) {
      final msg = error.message.trim();
      if (msg.isNotEmpty) return msg;
    }
    return error.toString();
  }

  CastErrorEvent _nextErrorEvent(Object error, String contextMessage) {
    return CastErrorEvent(
      id: ++_errorSeq,
      error: error,
      contextMessage: contextMessage,
    );
  }

  Future<void> _clearPersistedLastRoomCode() async {
    try {
      await ref.read(secureKvStoreProvider).delete(kLastCastRoomKvKey);
    } catch (_) {}
  }

  @override
  CastUiState build() {
    _disposed = false;
    final savedScrollMode =
        ref.read(libraryControllerProvider).settings.castScrollControl;
    try {
      _lifecycleListener = AppLifecycleListener(
        onPause: handleAppBackgrounded,
        onHide: handleAppBackgrounded,
        onResume: handleAppResumed,
      );
    } catch (_) {
      // Pure ProviderContainer unit tests without WidgetsBinding.
    }
    ref.onDispose(() {
      _disposed = true;
      _lifecycleListener?.dispose();
      _lifecycleListener = null;
      _teardownTransport();
    });
    return CastUiState(
      memberName: CastService.generateFriendlyName(),
      scrollMode: savedScrollMode,
    );
  }

  void setMemberName(String name) {
    final clean = name.trim();
    if (clean.isNotEmpty) {
      state = state.copyWith(memberName: clean);
    }
  }

  void setSpectatorToggles({
    bool? autoOpenSong,
    bool? followScroll,
    bool? followTransposition,
    bool? showChords,
  }) {
    state = state.copyWith(
      autoOpenSong: autoOpenSong,
      followScroll: followScroll,
      followTransposition: followTransposition,
      showChords: showChords,
    );
  }

  void setScrollMode(CastScrollControl mode) {
    state = state.copyWith(scrollMode: mode);
    final settings = ref.read(libraryControllerProvider).settings;
    if (settings.castScrollControl != mode) {
      unawaited(
        ref
            .read(libraryControllerProvider.notifier)
            .updateSettings(settings.copyWith(castScrollControl: mode)),
      );
    }
  }

  void _dropIfStaleJoin(CastService service, int gen, String joinedShortId) {
    if (!_disposed &&
        gen != _joinGeneration &&
        state.shortId != joinedShortId) {
      unawaited(service.dropFromSession(joinedShortId).catchError((Object _) {}));
    }
  }

  Future<bool> rejoinPreviousRoom() async {
    final gen = ++_joinGeneration;
    _teardownTransport();
    _resetReconnectTracking();
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      final service = ref.read(castServiceProvider);
      final joined = await service.rejoinSession();
      if (_disposed || gen != _joinGeneration) {
        _dropIfStaleJoin(service, gen, joined.shortId);
        return false;
      }
      final session = await service.getSession(joined.shortId);
      if (_disposed || gen != _joinGeneration) {
        _dropIfStaleJoin(service, gen, joined.shortId);
        return false;
      }
      state = state.copyWith(
        isBusy: false,
        shortId: joined.shortId,
        publicMemberId: joined.publicMemberId,
        memberName: joined.memberName,
        session: session,
        reconnectAttempts: 0,
        latestEvent: CastRoomEvent(
          id: ++_eventSeq,
          kind: CastRoomEventKind.rejoined,
          memberName: joined.memberName,
        ),
      );
      _connectWebSocket(joined.shortId);
      unawaited(
        ref
            .read(libraryControllerProvider.notifier)
            .recordRatingMilestone(RatingMilestones.playlistOrCast),
      );
      return true;
    } catch (e) {
      if (_disposed || gen != _joinGeneration) return false;
      state = state.copyWith(
        isBusy: false,
        error: 'No active previous room found: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(
          e,
          'Could not rejoin previous SongCast room',
        ),
      );
      return false;
    }
  }

  Future<void> promoteMember(String memberPublicId) async {
    if (!state.isPresenter || state.shortId == null) return;
    try {
      await ref
          .read(castServiceProvider)
          .promoteMember(state.shortId!, memberPublicId);
      if (_disposed) return;
      await refreshSession();
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        error: 'Could not promote member: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Could not promote member'),
      );
    }
  }

  Future<bool> createRoom({String? memberName}) async {
    final gen = ++_joinGeneration;
    _teardownTransport();
    _resetReconnectTracking();
    final name = (memberName?.trim().isNotEmpty == true)
        ? memberName!.trim()
        : (state.memberName.isNotEmpty
              ? state.memberName
              : CastService.generateFriendlyName());
    state = state.copyWith(isBusy: true, clearError: true, memberName: name);
    try {
      final service = ref.read(castServiceProvider);
      final joined = await service.createOrRejoinSession(name);
      if (_disposed || gen != _joinGeneration) {
        _dropIfStaleJoin(service, gen, joined.shortId);
        return false;
      }
      final session = await service.getSession(joined.shortId);
      if (_disposed || gen != _joinGeneration) {
        _dropIfStaleJoin(service, gen, joined.shortId);
        return false;
      }
      state = state.copyWith(
        isBusy: false,
        shortId: joined.shortId,
        publicMemberId: joined.publicMemberId,
        memberName: joined.memberName,
        session: session,
        reconnectAttempts: 0,
        latestEvent: joined.rejoined
            ? CastRoomEvent(
                id: ++_eventSeq,
                kind: CastRoomEventKind.rejoined,
                memberName: joined.memberName,
              )
            : null,
        clearLatestEvent: !joined.rejoined,
      );
      _connectWebSocket(joined.shortId);
      unawaited(
        ref
            .read(libraryControllerProvider.notifier)
            .recordRatingMilestone(RatingMilestones.playlistOrCast),
      );
      return true;
    } catch (e) {
      if (_disposed || gen != _joinGeneration) return false;
      state = state.copyWith(
        isBusy: false,
        error: 'Could not start room: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Could not start SongCast room'),
      );
      return false;
    }
  }

  Future<bool> joinRoom(String rawShortId, {String? memberName}) async {
    final shortId = CastService.normalizeRoomCode(rawShortId);
    if (shortId.isEmpty) {
      state = state.copyWith(error: 'Enter a 6-digit room code.');
      return false;
    }
    final gen = ++_joinGeneration;
    _teardownTransport();
    _resetReconnectTracking();
    final name = (memberName?.trim().isNotEmpty == true)
        ? memberName!.trim()
        : (state.memberName.isNotEmpty
              ? state.memberName
              : CastService.generateFriendlyName());
    state = state.copyWith(isBusy: true, clearError: true, memberName: name);
    try {
      final service = ref.read(castServiceProvider);
      final joined = await service.joinSession(shortId, name);
      if (_disposed || gen != _joinGeneration) {
        _dropIfStaleJoin(service, gen, joined.shortId);
        return false;
      }
      final session = await service.getSession(joined.shortId);
      if (_disposed || gen != _joinGeneration) {
        _dropIfStaleJoin(service, gen, joined.shortId);
        return false;
      }
      state = state.copyWith(
        isBusy: false,
        shortId: joined.shortId,
        publicMemberId: joined.publicMemberId,
        memberName: joined.memberName,
        session: session,
        reconnectAttempts: 0,
        latestEvent: joined.rejoined
            ? CastRoomEvent(
                id: ++_eventSeq,
                kind: CastRoomEventKind.rejoined,
                memberName: joined.memberName,
              )
            : null,
        clearLatestEvent: !joined.rejoined,
      );
      _connectWebSocket(joined.shortId);
      unawaited(
        ref
            .read(libraryControllerProvider.notifier)
            .recordRatingMilestone(RatingMilestones.playlistOrCast),
      );
      return true;
    } catch (e) {
      if (_disposed || gen != _joinGeneration) return false;
      state = state.copyWith(
        isBusy: false,
        error: 'Could not join room: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Could not join SongCast room'),
      );
      return false;
    }
  }

  Future<void> leaveRoom() async {
    _joinGeneration++;
    final room = state.shortId;
    _teardownTransport();
    _resetReconnectTracking();
    state = state.copyWith(
      status: CastConnectionStatus.disconnected,
      clearRoom: true,
      clearSession: true,
      clearError: true,
      clearLatestErrorEvent: true,
      reconnectAttempts: 0,
      explicitLeaveSeq: state.explicitLeaveSeq + 1,
    );
    await _clearPersistedLastRoomCode();
    if (room != null && room.isNotEmpty) {
      try {
        await ref.read(castServiceProvider).dropFromSession(room);
      } catch (_) {}
    }
  }

  /// Authoritative state reconciliation (`GET /api/v2/cast/{shortId}`).
  ///
  /// Automatic background/resume/reconnect refreshes pass
  /// [silentOnTransientError] = `true` so transient network blips retry quietly
  /// and only surface a snackbar after [maxSilentReconnectFailures] consecutive
  /// failures (while 404 room expiration and explicit actions report immediately).
  Future<void> refreshSession({bool silentOnTransientError = false}) async {
    final shortId = state.shortId;
    if (_disposed || shortId == null || shortId.isEmpty) {
      _refreshQueued = false;
      _refreshQueuedSilent = true;
      return;
    }
    if (_refreshInFlight) {
      _refreshQueued = true;
      _refreshQueuedSilent = _refreshQueuedSilent && silentOnTransientError;
      return;
    }
    _refreshInFlight = true;
    try {
      final session = await ref.read(castServiceProvider).getSession(shortId);
      if (_disposed || state.shortId != shortId) return;
      _consecutiveRefreshFailures = 0;
      _reportedReconnectError = false;
      final prevSession = state.session;
      CastRoomEvent? roomEvent;
      if (prevSession != null && prevSession.shortId == session.shortId) {
        roomEvent = _detectRoomEvent(prevSession, session);
      }
      state = state.copyWith(
        session: session,
        clearError: true,
        latestEvent: roomEvent,
      );
    } on ApiException catch (e) {
      if (_disposed || state.shortId != shortId) return;
      if (e.statusCode == 404) {
        _refreshQueued = false;
        _refreshQueuedSilent = true;
        _teardownTransport();
        _resetReconnectTracking();
        unawaited(_clearPersistedLastRoomCode());
        state = state.copyWith(
          status: CastConnectionStatus.disconnected,
          clearRoom: true,
          clearSession: true,
          reconnectAttempts: 0,
          error: 'This SongCast room has ended or expired.',
          latestErrorEvent: _nextErrorEvent(
            e,
            'This SongCast room has ended or expired',
          ),
        );
      } else {
        _handleRefreshTransientError(
          e,
          shortId: shortId,
          silentOnTransientError: silentOnTransientError,
        );
      }
    } catch (e) {
      if (_disposed || state.shortId != shortId) return;
      _handleRefreshTransientError(
        e,
        shortId: shortId,
        silentOnTransientError: silentOnTransientError,
      );
    } finally {
      _refreshInFlight = false;
      final shouldRetry = _refreshQueued;
      final retrySilent = _refreshQueuedSilent;
      _refreshQueued = false;
      _refreshQueuedSilent = true;
      if (shouldRetry && !_disposed && state.shortId == shortId) {
        unawaited(refreshSession(silentOnTransientError: retrySilent));
      }
    }
  }

  void _handleRefreshTransientError(
    Object error, {
    required String shortId,
    required bool silentOnTransientError,
  }) {
    _consecutiveRefreshFailures++;
    final shouldEmit =
        !silentOnTransientError ||
        (_consecutiveRefreshFailures >= maxSilentReconnectFailures &&
            !_reportedReconnectError);
    if (shouldEmit) {
      if (silentOnTransientError) {
        _reportedReconnectError = true;
      }
      state = state.copyWith(
        status: silentOnTransientError
            ? CastConnectionStatus.reconnecting
            : state.status,
        error: 'Sync warning: ${_shortErrorText(error)}',
        latestErrorEvent: _nextErrorEvent(error, 'SongCast sync warning'),
      );
    } else if (state.status == CastConnectionStatus.connected) {
      state = state.copyWith(status: CastConnectionStatus.reconnecting);
    }
    if (silentOnTransientError &&
        _reconnectTimer == null &&
        _channel == null &&
        state.shortId == shortId) {
      _scheduleReconnect(shortId);
    }
  }

  Future<void> presentSongItem(
    SongListItem item, {
    int transposition = 0,
    SongVersion? version,
    Playlist? playlist,
    int? playlistIndex,
  }) async {
    if (!state.isPresenter || state.shortId == null) return;
    final shortId = state.shortId!;
    final ver = version ?? item.publicSong?.defaultVersion;
    final content = ver?.content ?? item.customSong?.content ?? '';
    final notation =
        ver?.chordsNotation ??
        item.customSong?.chordsNotation ??
        ChordsNotation.english;
    final metadata = <String, Object?>{
      if (item.publicSong != null) ...item.publicSong!.metadata,
      if (ver != null) ...ver.metadata,
      if (item.customSong != null) ...item.customSong!.metadata,
      if (ver?.language != null) 'language': ver!.language,
      if (item.customSong?.language != null)
        'language': item.customSong!.language,
    };

    try {
      final castService = ref.read(castServiceProvider);
      if (playlist != null) {
        final built = _buildCastPlaylistPayload(
          playlist,
          targetRawIndex: playlistIndex,
          targetSongId: item.ref.songId,
        );
        if (built.songs.isNotEmpty) {
          final alreadyAttached = _playlistMatchesCast(
            state.session?.playlist,
            playlist.name,
            built.songs,
          );
          if (!alreadyAttached) {
            await castService.setPlaylist(
              shortId,
              name: playlist.name,
              songs: built.songs,
            );
            if (_disposed || state.shortId != shortId) return;
          }
          if (built.targetMappedIndex != null) {
            await castService.selectPlaylistItem(
              shortId,
              index: built.targetMappedIndex!,
            );
            if (_disposed || state.shortId != shortId) return;
            final isNonDefaultVersion =
                version != null &&
                item.publicSong != null &&
                version.id != item.publicSong!.defaultVersion?.id;
            if (isNonDefaultVersion) {
              await castService.selectSong(
                shortId,
                id: item.ref.songId,
                title: item.title,
                artist: item.artistDisplay,
                content: content,
                chordsNotation: notation,
                songTransposition: transposition,
                metadata: metadata,
              );
              if (_disposed || state.shortId != shortId) return;
            } else if (transposition != 0) {
              await castService.updateTransposition(shortId, transposition);
              if (_disposed || state.shortId != shortId) return;
            }
            await refreshSession();
            return;
          }
        }
      }

      await castService.selectSong(
        shortId,
        id: item.ref.songId,
        title: item.title,
        artist: item.artistDisplay,
        content: content,
        chordsNotation: notation,
        songTransposition: transposition,
        metadata: metadata,
      );
      if (_disposed || state.shortId != shortId) return;
      await refreshSession();
    } catch (e) {
      if (_disposed || state.shortId != shortId) return;
      state = state.copyWith(
        error: 'Failed to cast song: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Failed to cast song'),
      );
    }
  }

  Future<void> clearPresentedSong() async {
    if (!state.isPresenter || state.shortId == null) return;
    final shortId = state.shortId!;
    try {
      await ref.read(castServiceProvider).deselectSong(shortId);
      if (_disposed || state.shortId != shortId) return;
      await refreshSession();
    } catch (e) {
      if (_disposed || state.shortId != shortId) return;
      state = state.copyWith(
        error: 'Failed to clear song: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Failed to clear song'),
      );
    }
  }

  Future<void> broadcastTransposition(int transposedBy) async {
    if (!state.isPresenter || state.shortId == null) return;
    try {
      await ref
          .read(castServiceProvider)
          .updateTransposition(state.shortId!, transposedBy);
    } catch (_) {}
  }

  void broadcastScrollThrottled({
    required double viewStartLines,
    required double viewEndLines,
    String? visibleText,
    double? scrollFraction,
  }) {
    if (!state.isPresenter ||
        state.shortId == null ||
        state.scrollMode == CastScrollControl.none) {
      return;
    }
    _pendingScroll = CastScroll(
      viewStart: viewStartLines,
      viewEnd: viewEndLines,
      visibleText: visibleText,
      mode: state.scrollMode,
      scrollFraction: scrollFraction?.clamp(0.0, 1.0),
    );
    if (_scrollThrottleTimer != null) return;
    _scrollThrottleTimer = Timer(const Duration(milliseconds: 250), () {
      _scrollThrottleTimer = null;
      final payload = _pendingScroll;
      _pendingScroll = null;
      final shortId = state.shortId;
      if (payload != null && shortId != null && state.isPresenter) {
        unawaited(
          ref
              .read(castServiceProvider)
              .updateScroll(shortId, payload)
              .catchError((_) {}),
        );
      }
    });
  }

  ({List<Map<String, Object?>> songs, int? targetMappedIndex})
  _buildCastPlaylistPayload(
    Playlist playlist, {
    int? targetRawIndex,
    String? targetSongId,
  }) {
    final library = ref.read(libraryControllerProvider);
    final publicById = {for (final s in library.publicSongs) s.id: s};
    final customById = {for (final c in library.customSongs) c.id: c};
    final songs = <Map<String, Object?>>[];
    int? targetMappedIndex;
    int? fallbackSongIdIndex;

    for (var i = 0; i < playlist.songs.length; i++) {
      final songRef = playlist.songs[i];
      if (songRef.isCustom) {
        final custom = customById[songRef.songId];
        if (custom == null) continue;
        final mappedIdx = songs.length;
        if (targetRawIndex != null && i == targetRawIndex) {
          targetMappedIndex = mappedIdx;
        } else if (targetSongId != null && custom.id == targetSongId) {
          fallbackSongIdIndex ??= mappedIdx;
        }
        songs.add(<String, Object?>{
          'id': custom.id,
          'title': custom.title,
          if (custom.artist != null && custom.artist!.trim().isNotEmpty)
            'artist': custom.artist!.trim(),
          'content': custom.content,
          'chords_notation_id':
              (custom.chordsNotation ?? ChordsNotation.english).id,
          'metadata': <String, Object?>{
            ...custom.metadata,
            if (custom.language != null) 'language': custom.language,
          },
        });
      } else {
        final pub = publicById[songRef.songId];
        final ver = pub?.defaultVersion;
        if (pub == null || ver == null) continue;
        final mappedIdx = songs.length;
        if (targetRawIndex != null && i == targetRawIndex) {
          targetMappedIndex = mappedIdx;
        } else if (targetSongId != null && pub.id == targetSongId) {
          fallbackSongIdIndex ??= mappedIdx;
        }
        songs.add(<String, Object?>{
          'id': pub.id,
          'title': pub.title,
          if (pub.artistsDisplay.isNotEmpty) 'artist': pub.artistsDisplay,
          'content': ver.content,
          'chords_notation_id':
              (ver.chordsNotation ?? ChordsNotation.english).id,
          'metadata': <String, Object?>{
            ...pub.metadata,
            ...ver.metadata,
            if (ver.language != null) 'language': ver.language,
          },
        });
      }
    }
    return (
      songs: songs,
      targetMappedIndex: targetMappedIndex ?? fallbackSongIdIndex,
    );
  }

  bool _playlistMatchesCast(
    CastPlaylist? existing,
    String playlistName,
    List<Map<String, Object?>> songs,
  ) {
    if (existing == null || existing.name != playlistName) return false;
    if (existing.songs.length != songs.length) return false;
    for (var i = 0; i < songs.length; i++) {
      if (existing.songs[i].id != songs[i]['id']) return false;
    }
    return true;
  }

  Future<void> attachLocalPlaylist(Playlist playlist) async {
    if (!state.isPresenter || state.shortId == null) return;
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      final songs = _buildCastPlaylistPayload(playlist).songs;
      if (songs.isEmpty) {
        throw StateError('Playlist has no playable songs.');
      }
      await ref
          .read(castServiceProvider)
          .setPlaylist(state.shortId!, name: playlist.name, songs: songs);
      await refreshSession();
      state = state.copyWith(isBusy: false);
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        error: 'Could not attach playlist: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Could not attach playlist'),
      );
    }
  }

  Future<void> selectPlaylistIndex(int index) async {
    if (!state.isPresenter || state.shortId == null) return;
    try {
      await ref
          .read(castServiceProvider)
          .selectPlaylistItem(state.shortId!, index: index);
      await refreshSession();
    } catch (e) {
      state = state.copyWith(
        error: 'Could not switch track: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Could not switch track'),
      );
    }
  }

  Future<void> nextTrack() async {
    if (!state.isPresenter || state.shortId == null) return;
    try {
      await ref.read(castServiceProvider).nextPlaylistSong(state.shortId!);
      await refreshSession();
    } catch (e) {
      state = state.copyWith(
        error: 'Could not advance track: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Could not advance track'),
      );
    }
  }

  Future<void> previousTrack() async {
    if (!state.isPresenter || state.shortId == null) return;
    try {
      await ref.read(castServiceProvider).previousPlaylistSong(state.shortId!);
      await refreshSession();
    } catch (e) {
      state = state.copyWith(
        error: 'Could not go to previous track: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(
          e,
          'Could not go to previous track',
        ),
      );
    }
  }

  Future<void> clearPlaylist() async {
    if (!state.isPresenter || state.shortId == null) return;
    try {
      await ref.read(castServiceProvider).clearPlaylist(state.shortId!);
      await refreshSession();
    } catch (e) {
      state = state.copyWith(
        error: 'Could not clear playlist: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Could not clear playlist'),
      );
    }
  }

  CastRoomEvent? _detectRoomEvent(CastSession prev, CastSession next) {
    final myId = state.publicMemberId;

    // 1. Incoming chat message from another member (highest priority)
    CastRoomEvent? chatEvent;
    final newMessages = _findNewChatMessages(
      prev.chatMessages,
      next.chatMessages,
    );
    for (final msg in newMessages) {
      if (_consumePendingLocalChat(msg)) continue;
      chatEvent = CastRoomEvent(
        id: ++_eventSeq,
        kind: CastRoomEventKind.chatMessage,
        memberName: msg.author,
        text: msg.text,
      );
    }
    if (chatEvent != null) return chatEvent;

    // 2. Presenter selected a new song (notify other members)
    final prevSong = prev.song;
    final nextSong = next.song;
    final songChanged =
        nextSong != null &&
        (prevSong == null ||
            prevSong.id != nextSong.id ||
            prevSong.title != nextSong.title);
    if (songChanged && nextSong.chosenBy != myId) {
      var presenterName = '';
      for (final m in next.members) {
        if (m.publicMemberId == nextSong.chosenBy) {
          presenterName = m.name;
          break;
        }
      }
      if (presenterName.isEmpty) {
        for (final m in next.members) {
          if (m.isOwner) {
            presenterName = m.name;
            break;
          }
        }
      }
      return CastRoomEvent(
        id: ++_eventSeq,
        kind: CastRoomEventKind.songPresented,
        memberName: presenterName,
        songTitle: nextSong.title,
      );
    }

    // 3. Another member joined the room
    final prevMemberIds = {for (final m in prev.members) m.publicMemberId};
    for (final m in next.members) {
      if (m.publicMemberId != myId &&
          !prevMemberIds.contains(m.publicMemberId)) {
        return CastRoomEvent(
          id: ++_eventSeq,
          kind: CastRoomEventKind.memberJoined,
          memberName: m.name,
        );
      }
    }

    // 4. Another member left the room
    final nextMemberIds = {for (final m in next.members) m.publicMemberId};
    for (final m in prev.members) {
      if (m.publicMemberId != myId &&
          !nextMemberIds.contains(m.publicMemberId)) {
        return CastRoomEvent(
          id: ++_eventSeq,
          kind: CastRoomEventKind.memberLeft,
          memberName: m.name,
        );
      }
    }

    // 5. Member promoted to Presenter (supports multiple co-presenters)
    final prevOwnerIds = {
      for (final m in prev.members)
        if (m.isOwner) m.publicMemberId,
    };
    for (final m in next.members) {
      if (m.isOwner && !prevOwnerIds.contains(m.publicMemberId)) {
        return CastRoomEvent(
          id: ++_eventSeq,
          kind: CastRoomEventKind.presenterPromoted,
          memberName: m.name,
          isSelf: m.publicMemberId == myId,
        );
      }
    }

    return null;
  }

  Future<void> sendChat(String text) async {
    final clean = text.trim();
    if (!state.isInRoom || clean.isEmpty) return;
    final shortId = state.shortId!;
    _pendingLocalChatTexts.add(clean);
    try {
      await ref.read(castServiceProvider).sendChatMessage(shortId, clean);
      if (_disposed || state.shortId != shortId) return;
      await refreshSession();
    } catch (e) {
      if (_disposed || state.shortId != shortId) return;
      _pendingLocalChatTexts.remove(clean);
      state = state.copyWith(
        error: 'Could not send message: ${_shortErrorText(e)}',
        latestErrorEvent: _nextErrorEvent(e, 'Could not send chat message'),
      );
    }
  }

  static bool _sameChatMessage(CastChatMessage a, CastChatMessage b) {
    return a.timestampSec == b.timestampSec &&
        a.author == b.author &&
        a.text == b.text;
  }

  static List<CastChatMessage> _findNewChatMessages(
    List<CastChatMessage> previous,
    List<CastChatMessage> next,
  ) {
    if (next.isEmpty) return const [];
    if (previous.isEmpty) return next;
    final maxOverlap = previous.length < next.length
        ? previous.length
        : next.length;
    for (var overlap = maxOverlap; overlap > 0; overlap--) {
      var matches = true;
      final prevStart = previous.length - overlap;
      for (var i = 0; i < overlap; i++) {
        if (!_sameChatMessage(previous[prevStart + i], next[i])) {
          matches = false;
          break;
        }
      }
      if (matches) {
        return next.sublist(overlap);
      }
    }
    return next;
  }

  bool _consumePendingLocalChat(CastChatMessage msg) {
    final myName = state.memberName.trim();
    final authorMatches = myName.isEmpty || msg.author.trim() == myName;
    if (!authorMatches) return false;
    final exactIdx = _pendingLocalChatTexts.indexOf(msg.text);
    if (exactIdx >= 0) {
      _pendingLocalChatTexts.removeAt(exactIdx);
      return true;
    }
    final prefixIdx = _pendingLocalChatTexts.indexWhere(
      (sent) => msg.text.isNotEmpty && sent.startsWith(msg.text),
    );
    if (prefixIdx >= 0) {
      _pendingLocalChatTexts.removeAt(prefixIdx);
      return true;
    }
    return false;
  }

  Future<CustomSong> saveCastSongLocally(CastSong song) async {
    final custom = song.toCustomSong(newId: _uuid.v4().replaceAll('-', ''));
    return ref
        .read(libraryControllerProvider.notifier)
        .saveCustomSong(custom, recordHistorySnapshot: false);
  }

  Future<Playlist?> saveCastPlaylistLocally() async {
    final pl = state.session?.playlist;
    if (pl == null || pl.songs.isEmpty) return null;
    final notifier = ref.read(libraryControllerProvider.notifier);
    final publicById = {
      for (final s in ref.read(libraryControllerProvider).publicSongs) s.id: s,
    };

    final refs = <SongRef>[];
    for (final s in pl.songs) {
      if (publicById.containsKey(s.id)) {
        refs.add(SongRef(songId: s.id, isCustom: false));
      } else {
        final saved = await saveCastSongLocally(s);
        refs.add(SongRef(songId: saved.id, isCustom: true));
      }
    }

    final created = await notifier.createPlaylist(pl.name);
    await notifier.setPlaylistSongs(created.id, refs);
    return created;
  }

  void _connectWebSocket(String shortId) {
    if (_disposed) return;
    _teardownSocketOnly();
    state = state.copyWith(
      status: state.reconnectAttempts == 0
          ? CastConnectionStatus.connecting
          : CastConnectionStatus.reconnecting,
    );

    try {
      final channel = ref.read(castServiceProvider).openEventStream(shortId);
      _channel = channel;
      _resetHeartbeatWatchdog(shortId);

      _wsSub = channel.stream.listen(
        (message) {
          if (_disposed || _channel != channel || state.shortId != shortId) {
            return;
          }
          _resetHeartbeatWatchdog(shortId);
          _lastWsActivityAt = clock();
          if (state.status != CastConnectionStatus.connected) {
            state = state.copyWith(
              status: CastConnectionStatus.connected,
              reconnectAttempts: 0,
              clearError: true,
            );
          }
          final event = CastService.parseWsMessage(message);
          if (event != null) {
            unawaited(refreshSession(silentOnTransientError: true));
          }
        },
        onError: (_) => _scheduleReconnect(shortId, channel: channel),
        onDone: () => _scheduleReconnect(shortId, channel: channel),
        cancelOnError: true,
      );

      unawaited(
        channel.ready.then(
          (_) {
            if (_disposed || _channel != channel || state.shortId != shortId) {
              return;
            }
            _lastWsActivityAt = clock();
            state = state.copyWith(
              status: CastConnectionStatus.connected,
              reconnectAttempts: 0,
              clearError: true,
            );
          },
          onError: (_) {
            _scheduleReconnect(shortId, channel: channel);
          },
        ),
      );
    } catch (_) {
      _scheduleReconnect(shortId);
    }
  }

  void _resetHeartbeatWatchdog(String shortId) {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer(heartbeatTimeout, () {
      if (!_disposed && state.shortId == shortId) {
        _scheduleReconnect(shortId);
      }
    });
  }

  void _scheduleReconnect(String shortId, {WebSocketChannel? channel}) {
    if (_disposed || state.shortId != shortId) return;
    if (channel != null && !identical(_channel, channel)) {
      return;
    }
    _teardownSocketOnly();

    final attempt = state.reconnectAttempts;
    final delay = attempt < _reconnectBackoff.length
        ? _reconnectBackoff[attempt]
        : _reconnectBackoff.last;

    state = state.copyWith(
      status: CastConnectionStatus.reconnecting,
      reconnectAttempts: attempt + 1,
    );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      if (_disposed || state.shortId != shortId) return;
      _connectWebSocket(shortId);
      unawaited(refreshSession(silentOnTransientError: true));
    });
  }

  void _teardownSocketOnly() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }

  void _teardownTransport() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _scrollThrottleTimer?.cancel();
    _scrollThrottleTimer = null;
    _pendingScroll = null;
    _pendingLocalChatTexts.clear();
    _teardownSocketOnly();
  }
}

final castControllerProvider = NotifierProvider<CastController, CastUiState>(
  CastController.new,
);
