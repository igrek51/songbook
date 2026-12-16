import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../core/storage/debounced_saver.dart';
import '../../core/storage/storage_providers.dart';
import '../../l10n/app_strings.dart';
import '../../platform/platform_bridge.dart';
import '../cast/cast_controller.dart';
import '../cast/cast_preview_bar.dart';
import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';
import '../shares/share_screens.dart';
import 'autoscroll_controller.dart';
import 'chord_diagrams_screen.dart';
import 'lyrics_canvas.dart';
import 'preview_panels.dart';
import 'strumming_bar.dart';

enum _DockedPanel { none, transpose, autoscroll, cast }

/// Full Song Preview screen powered by `CustomPainter` + [LyricsPipeline],
/// 5-state eye-focus autoscroll, docked Transpose/Autoscroll/SongCast panels,
/// modal Quick Settings & Chord Diagrams, multi-version switching, and strumming bar.
class SongPreviewScreen extends ConsumerStatefulWidget {
  const SongPreviewScreen({
    super.key,
    required this.songId,
    required this.isCustom,
    this.isCastLive = false,
    this.playlistId,
    this.playlistIndex,
  });

  final String songId;
  final bool isCustom;
  final bool isCastLive;
  final String? playlistId;
  final int? playlistIndex;

  @override
  ConsumerState<SongPreviewScreen> createState() => _SongPreviewScreenState();
}

class _SongPreviewScreenState extends ConsumerState<SongPreviewScreen> {
  final LyricsCanvasController _canvasController = LyricsCanvasController();
  late final AutoscrollController _autoscrollController;
  late final LibraryController _libraryController;
  late final DebouncedSaver<double> _fontSizeSaver;
  final FocusNode _keyboardFocusNode = FocusNode();
  StreamSubscription<PlatformEvent>? _platformEventSub;
  PlatformBridge? _platformBridge;
  Timer? _hudTimer;

  int _transposition = 0;
  int _selectedVersionIndex = 0;
  bool _isFullscreen = false;
  bool _toolbarExpanded = true;
  _DockedPanel _activePanel = _DockedPanel.none;
  List<String> _uniqueChords = const [];
  String? _detectedKeyLabel;
  ArrangedLyricsResult? _lastPipelineResult;
  bool _presenterBroadcastedInitial = false;
  double _lastAppliedCastScrollStart = -1;
  bool _spectatorShowFullLyrics = false;
  String? _hudMessage;
  bool _autostartTriggered = false;
  double? _liveFontSize;
  double? _lastSettingsFontSize;
  late AppSettings _latestSettings;
  bool _appliedKeepScreenOn = false;
  bool _appliedVolumeIntercept = false;
  bool _appliedMediaIntercept = false;

  SongRef get _songRef =>
      SongRef(songId: widget.songId, isCustom: widget.isCustom);

  @override
  void initState() {
    super.initState();
    _libraryController = ref.read(libraryControllerProvider.notifier);
    final settings = ref.read(libraryControllerProvider).settings;
    _latestSettings = settings;
    _lastSettingsFontSize = settings.fontSize;
    _fontSizeSaver = DebouncedSaver<double>(
      delay: const Duration(milliseconds: 350),
      onSave: (nextSize) async {
        final current = mounted
            ? ref.read(libraryControllerProvider).settings
            : _latestSettings;
        if ((current.fontSize - nextSize).abs() < 0.05) return;
        await _libraryController.updateSettings(
          current.copyWith(fontSize: nextSize),
        );
      },
      onError: (_, _) {},
    );
    if (widget.isCastLive) {
      _activePanel = _DockedPanel.cast;
    }
    _autoscrollController = AutoscrollController(
      viewport: _canvasController,
      initialSpeed: settings.autoscrollSpeed,
      autoSpeedAdjustment: settings.autoscrollSpeedAutoAdjustment,
      volumeKeysSpeedControl: settings.autoscrollSpeedVolumeKeys,
      forwardNextSong: settings.autoscrollForwardNextSong,
      hasNextSong: () => _resolvePlaylistStep(1) != null,
      onAdvanceNextSong: _openNextPlaylistSong,
      onSpeedChanged: _handleAutoscrollSpeedChanged,
    );
    _autoscrollController.addListener(_syncEyeFocusToCanvas);
    _canvasController.addListener(_onCanvasChanged);
    if (!widget.isCastLive) {
      unawaited(_loadSongTweaks());
    }
    _attachPlatformHardware(settings);
    if (settings.autoscrollAutostart && !widget.isCastLive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_autostartTriggered) {
          _autostartTriggered = true;
          _autoscrollController.start();
          final s = AppStrings.of(context);
          _showHudMessage(
            s.t('Autoscroll started', 'Autoprzewijanie uruchomione'),
          );
        }
      });
    }
  }

  void _showHudMessage(String message) {
    _hudTimer?.cancel();
    if (!mounted) return;
    setState(() => _hudMessage = message);
    _hudTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _hudMessage = null);
    });
  }

  ({Playlist playlist, int currentIndex, SongRef targetRef, int targetIndex})?
  _resolvePlaylistStep(int delta) {
    final pid = widget.playlistId;
    if (pid == null || pid.isEmpty) return null;
    final library = ref.read(libraryControllerProvider);
    final playlist = library.playlists.where((p) => p.id == pid).firstOrNull;
    if (playlist == null || playlist.songs.isEmpty) return null;
    final idx =
        widget.playlistIndex ??
        playlist.songs.indexWhere((s) => s.storageKey == _songRef.storageKey);
    if (idx < 0) return null;
    final nextIdx = idx + delta;
    if (nextIdx < 0 || nextIdx >= playlist.songs.length) return null;
    return (
      playlist: playlist,
      currentIndex: idx,
      targetRef: playlist.songs[nextIdx],
      targetIndex: nextIdx,
    );
  }

  void _openPlaylistSongStep(int delta) {
    final step = _resolvePlaylistStep(delta);
    if (step == null) return;
    _autoscrollController.stop();
    unawaited(
      ref.read(libraryControllerProvider.notifier).recordSongOpen(step.targetRef),
    );
    context.pushReplacement(
      songPreviewPath(
        step.targetRef,
        playlistId: step.playlist.id,
        playlistIndex: step.targetIndex,
      ),
    );
  }

  void _openNextPlaylistSong() {
    if (_resolvePlaylistStep(1) != null) {
      _openPlaylistSongStep(1);
    } else {
      _openAnotherRandomSong(_songRef);
    }
  }

  void _toggleAutoscrollWithHud() {
    final s = AppStrings.of(context);
    final wasRunning = _autoscrollController.isRunning;
    _autoscrollController.toggle();
    _showHudMessage(
      wasRunning
          ? s.t('Autoscroll paused', 'Autoprzewijanie wstrzymane')
          : s.t('Autoscroll started', 'Autoprzewijanie uruchomione'),
    );
  }

  void _attachPlatformHardware(AppSettings settings) {
    final bridge = ref.read(platformBridgeProvider);
    _platformBridge = bridge;
    _syncPlatformHardware(settings, force: true);
    _platformEventSub = bridge.events.listen(_handlePlatformEvent);
  }

  void _syncPlatformHardware(AppSettings settings, {bool force = false}) {
    final bridge = _platformBridge;
    if (bridge == null) return;
    final wantWake = settings.keepScreenOn;
    final wantVol = settings.autoscrollSpeedVolumeKeys;
    final wantMedia =
        settings.mediaButtonBehaviour != MediaButtonBehaviour.doNothing;

    if (force || wantWake != _appliedKeepScreenOn) {
      _appliedKeepScreenOn = wantWake;
      if (wantWake || !force) {
        unawaited(bridge.setWakeLock(wantWake));
      }
    }
    if (force || wantVol != _appliedVolumeIntercept) {
      _appliedVolumeIntercept = wantVol;
      if (wantVol || !force) {
        unawaited(bridge.setVolumeKeyIntercept(wantVol));
      }
    }
    if (force || wantMedia != _appliedMediaIntercept) {
      _appliedMediaIntercept = wantMedia;
      if (wantMedia || !force) {
        unawaited(bridge.setMediaButtonIntercept(wantMedia));
      }
    }
  }

  void _handlePlatformEvent(PlatformEvent event) {
    if (!mounted) return;
    final s = AppStrings.of(context);
    final settings = ref.read(libraryControllerProvider).settings;
    switch (event.type) {
      case PlatformEventType.volumeUp:
        if (settings.autoscrollSpeedVolumeKeys) {
          _autoscrollController.onVolumeUp();
          _showHudMessage(
            s.t(
              'Speed: ${_autoscrollController.speed.toStringAsFixed(2)}',
              'Prędkość: ${_autoscrollController.speed.toStringAsFixed(2)}',
            ),
          );
        }
      case PlatformEventType.volumeDown:
        if (settings.autoscrollSpeedVolumeKeys) {
          _autoscrollController.onVolumeDown();
          _showHudMessage(
            s.t(
              'Speed: ${_autoscrollController.speed.toStringAsFixed(2)}',
              'Prędkość: ${_autoscrollController.speed.toStringAsFixed(2)}',
            ),
          );
        }
      case PlatformEventType.mediaPlayPause:
        _handleMediaButtonPress(settings.mediaButtonBehaviour);
      case PlatformEventType.mediaNext:
        if (settings.mediaButtonBehaviour != MediaButtonBehaviour.doNothing) {
          _openNextPlaylistSong();
        }
      case PlatformEventType.mediaPrevious:
        if (settings.mediaButtonBehaviour != MediaButtonBehaviour.doNothing) {
          if (_resolvePlaylistStep(-1) != null) {
            _openPlaylistSongStep(-1);
          } else {
            _canvasController.resetScroll();
          }
        }
      case PlatformEventType.deepLink:
        break;
    }
  }

  void _handleMediaButtonPress(MediaButtonBehaviour behaviour) {
    switch (behaviour) {
      case MediaButtonBehaviour.doNothing:
        return;
      case MediaButtonBehaviour.nextSong:
        _openNextPlaylistSong();
      case MediaButtonBehaviour.scrollDown:
        if (_autoscrollController.isRunning) {
          _toggleAutoscrollWithHud();
        } else {
          _canvasController.scrollByPixels(
            dy: _canvasController.lineHeightPx * 6,
          );
        }
      case MediaButtonBehaviour.scrollDownNextSong:
        if (_canvasController.canScrollDown) {
          _canvasController.scrollByPixels(
            dy: _canvasController.lineHeightPx * 6,
          );
        } else {
          _openNextPlaylistSong();
        }
    }
  }

  void _syncEyeFocusToCanvas() {
    _canvasController.setEyeFocusLines(_autoscrollController.eyeFocusLines);
  }

  void _onCanvasChanged() {
    if (_autoscrollController.isRunning) {
      _broadcastPresenterScroll();
    }
  }

  void _broadcastPresenterScroll() {
    if (!mounted || _canvasController.lineHeightPx <= 0) return;
    final cast = ref.read(castControllerProvider);
    if (!cast.isPresenter) return;
    final startLines =
        _canvasController.scrollY / _canvasController.lineHeightPx;
    final slideCount = slideLineCountForMode(cast.scrollMode);
    String? visibleText;
    double endLines;
    if (slideCount > 0) {
      endLines = startLines + slideCount;
      final arranged = _lastPipelineResult?.arranged;
      if (arranged != null && arranged.lines.isNotEmpty) {
        final startIdx = startLines.round().clamp(0, arranged.lines.length - 1);
        final endIdx = (startIdx + slideCount).clamp(0, arranged.lines.length);
        final slice = <String>[];
        for (var i = startIdx; i < endIdx; i++) {
          final lineText = arranged.lines[i].fragments
              .where((f) => f.type != LyricsTextType.lineWrapper)
              .map((f) => f.text)
              .join(' ')
              .trimRight();
          slice.add(lineText);
        }
        visibleText = slice.join('\n').trim();
      }
    } else {
      final visibleLines =
          _canvasController.viewportHeightPx / _canvasController.lineHeightPx;
      endLines = startLines + visibleLines;
    }
    ref
        .read(castControllerProvider.notifier)
        .broadcastScrollThrottled(
          viewStartLines: startLines,
          viewEndLines: endLines,
          visibleText: visibleText,
        );
  }

  Future<void> _loadSongTweaks() async {
    final userStore = ref.read(userDataStoreProvider);
    final library = ref.read(libraryControllerProvider);
    final settings = library.settings;
    final tweak = await userStore.getTweak(_songRef);
    if (!mounted) return;

    var appliedCustomSpeed = false;
    if (tweak != null) {
      if (settings.restoreTransposition && tweak.transposition != 0) {
        setState(() => _transposition = tweak.transposition);
      }
      if (settings.autoscrollIndividualSpeed &&
          tweak.autoscrollSpeed != null) {
        _autoscrollController.setSpeed(
          tweak.autoscrollSpeed!,
          notifyPersistence: false,
        );
        appliedCustomSpeed = true;
      }
    }
    if (!appliedCustomSpeed) {
      final item = library.resolveRef(_songRef);
      final metaSpeed =
          item?.publicSong?.defaultVersion?.scrollSpeed ??
          item?.customSong?.scrollSpeed;
      if (metaSpeed != null && metaSpeed > 0.01 && metaSpeed <= 2.0) {
        _autoscrollController.setSpeed(metaSpeed, notifyPersistence: false);
      }
    }
  }

  void _handleAutoscrollSpeedChanged(double speed) {
    final settings = ref.read(libraryControllerProvider).settings;
    unawaited(
      ref
          .read(libraryControllerProvider.notifier)
          .updateSettings(settings.copyWith(autoscrollSpeed: speed)),
    );
    if (settings.autoscrollIndividualSpeed) {
      unawaited(_persistSongTweak(autoscrollSpeed: speed));
    }
  }

  Future<void> _persistSongTweak({
    int? transposition,
    double? autoscrollSpeed,
  }) async {
    final userStore = ref.read(userDataStoreProvider);
    final existing = await userStore.getTweak(_songRef);
    await userStore.upsertTweak(
      SongTweak(
        songRef: _songRef,
        transposition: transposition ?? existing?.transposition ?? _transposition,
        autoscrollSpeed: autoscrollSpeed ?? existing?.autoscrollSpeed,
      ),
    );
  }

  void _applyTransposition(int next, {bool showHud = true}) {
    final normalized = next.remainder(12);
    setState(() => _transposition = normalized);
    if (showHud) {
      final s = AppStrings.of(context);
      final label = normalized == 0
          ? '0'
          : (normalized > 0 ? '+$normalized' : '$normalized');
      _showHudMessage(s.t('Transpose: $label', 'Transpozycja: $label'));
    }
    final settings = ref.read(libraryControllerProvider).settings;
    if (!widget.isCastLive && settings.restoreTransposition) {
      unawaited(_persistSongTweak(transposition: normalized));
    }
    final cast = ref.read(castControllerProvider);
    if (cast.isPresenter) {
      unawaited(
        ref
            .read(castControllerProvider.notifier)
            .broadcastTransposition(normalized),
      );
    }
  }

  void _togglePanel(_DockedPanel panel) {
    setState(() {
      _activePanel = _activePanel == panel ? _DockedPanel.none : panel;
    });
  }

  void _openChordsSheet({String? initialChord}) {
    unawaited(
      showSongChordsSheet(
        context,
        ref,
        uniqueChords: _uniqueChords,
        initialChord: initialChord,
      ),
    );
  }

  void _triggerAction(
    PreviewTopBarAction action,
    SongListItem item,
  ) {
    switch (action) {
      case PreviewTopBarAction.transpose:
        _togglePanel(_DockedPanel.transpose);
      case PreviewTopBarAction.autoscroll:
        _togglePanel(_DockedPanel.autoscroll);
      case PreviewTopBarAction.chordDiagrams:
        _openChordsSheet();
      case PreviewTopBarAction.quickSettings:
        unawaited(showPreviewQuickSettingsSheet(context, ref));
      case PreviewTopBarAction.favourite:
        unawaited(
          ref
              .read(libraryControllerProvider.notifier)
              .toggleFavourite(item.ref),
        );
      case PreviewTopBarAction.randomSong:
        _openAnotherRandomSong(item.ref);
      case PreviewTopBarAction.cast:
        final cast = ref.read(castControllerProvider);
        if (cast.isInRoom) {
          _togglePanel(_DockedPanel.cast);
        } else {
          unawaited(context.push(AppRoutes.cast));
        }
    }
  }

  void _openAnotherRandomSong(SongRef exclude) {
    final picked = ref
        .read(libraryControllerProvider.notifier)
        .pickRandomSong(exclude: exclude);
    if (picked == null) return;
    _autoscrollController.stop();
    unawaited(
      ref.read(libraryControllerProvider.notifier).recordSongOpen(picked.ref),
    );
    context.pushReplacement(songPreviewPath(picked.ref));
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final primary = FocusManager.instance.primaryFocus?.context;
    if (primary != null &&
        (primary.widget is EditableText ||
            primary.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.gameButtonA) {
      _toggleAutoscrollWithHud();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (_autoscrollController.isRunning) {
        final s = AppStrings.of(context);
        _autoscrollController.onVolumeUp();
        _showHudMessage(
          s.t(
            'Speed: ${_autoscrollController.speed.toStringAsFixed(2)}',
            'Prędkość: ${_autoscrollController.speed.toStringAsFixed(2)}',
          ),
        );
      } else {
        _canvasController.scrollByPixels(
          dy: _canvasController.lineHeightPx * 3,
        );
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (_autoscrollController.isRunning) {
        final s = AppStrings.of(context);
        _autoscrollController.onVolumeDown();
        _showHudMessage(
          s.t(
            'Speed: ${_autoscrollController.speed.toStringAsFixed(2)}',
            'Prędkość: ${_autoscrollController.speed.toStringAsFixed(2)}',
          ),
        );
      } else {
        _canvasController.scrollByPixels(
          dy: -_canvasController.lineHeightPx * 3,
        );
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      _canvasController.scrollByPixels(
        dy: _canvasController.lineHeightPx * 10,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _canvasController.scrollByPixels(
        dy: -_canvasController.lineHeightPx * 10,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      _applyTransposition(_transposition + 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _applyTransposition(_transposition - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit0 ||
        key == LogicalKeyboardKey.numpad0) {
      _applyTransposition(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isMetaPressed) {
      _openAnotherRandomSong(_songRef);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isMetaPressed) {
      setState(() => _isFullscreen = !_isFullscreen);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_isFullscreen) {
        setState(() => _isFullscreen = false);
        return KeyEventResult.handled;
      }
      if (_activePanel != _DockedPanel.none) {
        setState(() => _activePanel = _DockedPanel.none);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    unawaited(_platformEventSub?.cancel());
    final bridge = _platformBridge;
    if (bridge != null) {
      unawaited(bridge.setWakeLock(false));
      unawaited(bridge.setVolumeKeyIntercept(false));
      unawaited(bridge.setMediaButtonIntercept(false));
    }
    _autoscrollController.removeListener(_syncEyeFocusToCanvas);
    _canvasController.removeListener(_onCanvasChanged);
    unawaited(_fontSizeSaver.dispose(flushPending: true));
    _autoscrollController.dispose();
    _canvasController.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final cast = ref.watch(castControllerProvider);
    final settings = library.settings;
    _latestSettings = settings;
    if (_lastSettingsFontSize != settings.fontSize) {
      _lastSettingsFontSize = settings.fontSize;
      if (!_fontSizeSaver.hasPending) {
        _liveFontSize = null;
      }
    }

    // Keep autoscroll toggles and native hardware hooks synced with live settings.
    _autoscrollController.autoSpeedAdjustment =
        settings.autoscrollSpeedAutoAdjustment;
    _autoscrollController.volumeKeysSpeedControl =
        settings.autoscrollSpeedVolumeKeys;
    _autoscrollController.forwardNextSong = settings.autoscrollForwardNextSong;
    _syncPlatformHardware(settings);

    final SongListItem? resolvedItem;
    if (widget.isCastLive) {
      final castSong = cast.session?.song;
      resolvedItem = castSong == null
          ? null
          : SongListItem.fromCustom(
              castSong.toCustomSong(newId: castSong.id),
            );
      // Spectator auto-follows presenter transposition & scroll when enabled.
      if (cast.isSpectator &&
          cast.followTransposition &&
          cast.session?.songTransposition != null &&
          cast.session!.songTransposition != _transposition) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(
              () => _transposition =
                  cast.session!.songTransposition!.remainder(12),
            );
          }
        });
      }
      final remoteScroll = cast.session?.scroll;
      if (cast.isSpectator &&
          cast.followScroll &&
          remoteScroll != null &&
          (remoteScroll.viewStart - _lastAppliedCastScrollStart).abs() > 0.05) {
        _lastAppliedCastScrollStart = remoteScroll.viewStart;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _canvasController.lineHeightPx > 0) {
            final targetPx =
                remoteScroll.viewStart * _canvasController.lineHeightPx;
            _canvasController.scrollByPixels(
              dy: targetPx - _canvasController.scrollY,
            );
          }
        });
      }
    } else {
      resolvedItem = library.resolveRef(_songRef);
      if (resolvedItem != null &&
          cast.isPresenter &&
          !_presenterBroadcastedInitial) {
        _presenterBroadcastedInitial = true;
        final broadcastItem = resolvedItem;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(
              ref
                  .read(castControllerProvider.notifier)
                  .presentSongItem(
                    broadcastItem,
                    transposition: _transposition,
                  ),
            );
          }
        });
      }
    }

    if (resolvedItem == null) {
      return Scaffold(
        drawer: const SongbookDrawer(),
        drawerEnableOpenDragGesture: false,
        appBar: AppBar(
          title: Text(
            widget.isCastLive ? s.drawerSongCast : s.t('Song', 'Piosenka'),
          ),
        ),
        body: Center(
          child: Text(
            widget.isCastLive
                ? s.t(
                    'Waiting for the presenter to select a song...',
                    'Oczekiwanie na wybór piosenki przez prowadzącego...',
                  )
                : s.t(
                    'Song not found in local catalog.',
                    'Nie znaleziono piosenki w lokalnym katalogu.',
                  ),
          ),
        ),
      );
    }

    final SongListItem item = resolvedItem;

    final versions = item.publicSong?.versions ?? const <SongVersion>[];
    final version = versions.isNotEmpty
        ? versions[_selectedVersionIndex.clamp(0, versions.length - 1)]
        : null;
    final rawContent = version?.content ?? item.customSong?.content ?? '';
    final sourceNotation =
        version?.chordsNotation ??
        item.customSong?.chordsNotation ??
        ChordsNotation.english;
    final strummingRaw =
        version?.strummingPattern ?? item.customSong?.strummingPattern;
    final tempoBpm = version?.tempoBpm ?? item.customSong?.tempoBpm;
    final metre = version?.metre ?? item.customSong?.metre;
    final strummingPattern =
        (strummingRaw != null && strummingRaw.trim().isNotEmpty)
        ? StrummingPattern.parse(
            strummingRaw,
            tempoBpm: tempoBpm,
            metre: metre,
          )
        : null;

    final isFav = library.isFavourite(item.ref);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final appBarBg = theme.appBarTheme.backgroundColor ?? songbookAppBarBlue;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final maxPinned = screenWidth < 340 ? 4 : (screenWidth < 520 ? 5 : 6);

    final pinnedActions = settings.previewTopBarActions.take(maxPinned).toList();
    final overflowActions = PreviewTopBarAction.values
        .where((a) => !pinnedActions.contains(a))
        .toList();

    final titleFontSize = item.title.length > 48
        ? 14.5
        : (item.title.length > 28 ? 15.5 : 17.0);
    final artistFontSize = item.artistDisplay.length > 40 ? 11.5 : 12.5;

    final activePlaylist = widget.playlistId == null
        ? null
        : library.playlists
              .where((p) => p.id == widget.playlistId)
              .firstOrNull;
    final activePlaylistIdx = activePlaylist == null
        ? -1
        : (widget.playlistIndex ??
              activePlaylist.songs.indexWhere(
                (s) => s.storageKey == _songRef.storageKey,
              ));

    final presenterSlideLines = cast.isPresenter
        ? slideLineCountForMode(cast.scrollMode)
        : 0;
    final remoteScroll = cast.session?.scroll;
    final spectatorSlideText =
        (widget.isCastLive &&
                cast.isSpectator &&
                cast.followScroll &&
                remoteScroll != null &&
                slideLineCountForMode(remoteScroll.mode) > 0 &&
                (remoteScroll.visibleText?.trim().isNotEmpty ?? false))
            ? remoteScroll.visibleText!.trim()
            : null;
    final showSpectatorSlides =
        spectatorSlideText != null && !_spectatorShowFullLyrics;

    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        drawer: const SongbookDrawer(),
        drawerEnableOpenDragGesture: false,
        body: Stack(
          children: [
            Column(
              children: [
                if (!_isFullscreen)
                  Material(
                    color: appBarBg,
                    elevation: 2,
                    child: SafeArea(
                      bottom: false,
                      child: IconTheme(
                        data: const IconThemeData(color: Colors.white),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Row 1: Hamburger + Back + multi-line Title & Artist + toolbar toggle.
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Builder(
                                    builder: (scaffoldCtx) => IconButton(
                                      tooltip: MaterialLocalizations.of(
                                        scaffoldCtx,
                                      ).openAppDrawerTooltip,
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.menu,
                                        color: Colors.white,
                                      ),
                                      onPressed: () =>
                                          Scaffold.of(scaffoldCtx).openDrawer(),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: MaterialLocalizations.of(
                                      context,
                                    ).backButtonTooltip,
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.arrow_back,
                                      color: Colors.white,
                                    ),
                                    onPressed: () {
                                      if (Navigator.of(context).canPop()) {
                                        Navigator.of(context).pop();
                                      } else {
                                        context.go(AppRoutes.top);
                                      }
                                    },
                                  ),
                                  const SizedBox(width: 2),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          item.title,
                                          softWrap: true,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: titleFontSize,
                                            fontWeight: FontWeight.w600,
                                            height: 1.2,
                                          ),
                                        ),
                                        if (item.artistDisplay.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 1,
                                            ),
                                            child: Text(
                                              item.artistDisplay,
                                              softWrap: true,
                                              style: TextStyle(
                                                color: Colors.white.withValues(
                                                  alpha: 0.85,
                                                ),
                                                fontSize: artistFontSize,
                                                height: 1.2,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: _toolbarExpanded
                                        ? s.t(
                                            'Collapse toolbar',
                                            'Zwiń pasek narzędzi',
                                          )
                                        : s.t(
                                            'Expand toolbar',
                                            'Rozwiń pasek narzędzi',
                                          ),
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      _toolbarExpanded
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                      color: Colors.white,
                                    ),
                                    onPressed: () => setState(
                                      () =>
                                          _toolbarExpanded = !_toolbarExpanded,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_toolbarExpanded) ...[
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                              // Row 2: Full-width collapsible toolbar below title and artist.
                              SizedBox(
                                height: 40,
                                child: Row(
                                children: [
                                  for (final action in pinnedActions)
                                    Expanded(
                                      child: Center(
                                        child: _buildTopBarActionButton(
                                          action,
                                          item,
                                          isFav,
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: Center(
                                      child: PopupMenuButton<String>(
                                        iconColor: Colors.white,
                                        padding: EdgeInsets.zero,
                                        tooltip: s.t(
                                          'More options',
                                          'Więcej opcji',
                                        ),
                                        onSelected: (choice) {
                                          if (choice == 'fullscreen') {
                                            setState(
                                              () => _isFullscreen = true,
                                            );
                                          } else if (choice == 'info') {
                                            unawaited(
                                              showSongDetailsDialog(
                                                context,
                                                item,
                                              ),
                                            );
                                          } else if (choice == 'playlist') {
                                            unawaited(
                                              showAddToPlaylistDialog(
                                                context,
                                                ref,
                                                item.ref,
                                              ),
                                            );
                                          } else if (choice == 'share') {
                                            unawaited(
                                              showShareSongDialog(
                                                context,
                                                ref,
                                                item,
                                              ),
                                            );
                                          } else if (choice == 'edit' &&
                                              item.customSong != null) {
                                            unawaited(
                                              context.push(
                                                '${AppRoutes.editor}/${Uri.encodeComponent(item.customSong!.id)}',
                                              ),
                                            );
                                          } else if (choice == 'copy' &&
                                              item.publicSong != null) {
                                            unawaited(
                                              ref
                                                  .read(
                                                    libraryControllerProvider
                                                        .notifier,
                                                  )
                                                  .copyPublicSongToCustom(
                                                    item.publicSong!,
                                                  )
                                                  .then((_) {
                                                    if (context.mounted) {
                                                      ScaffoldMessenger.of(
                                                        context,
                                                      ).showSnackBar(
                                                        SnackBar(
                                                          content: Text(
                                                            s.t(
                                                              'Saved "${item.title}" to My Songs',
                                                              'Zapisano "${item.title}" w Własnych',
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                    }
                                                  }),
                                            );
                                          } else {
                                            final parsed =
                                                PreviewTopBarAction.fromId(
                                                  choice,
                                                );
                                            if (parsed != null) {
                                              _triggerAction(parsed, item);
                                            }
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          for (final action in overflowActions)
                                            PopupMenuItem<String>(
                                              value: action.id,
                                              child: ListTile(
                                                dense: true,
                                                contentPadding: EdgeInsets.zero,
                                                leading: Icon(
                                                  _actionIcon(action, isFav),
                                                ),
                                                title: Text(
                                                  action ==
                                                          PreviewTopBarAction
                                                              .favourite
                                                      ? (isFav
                                                            ? s.t(
                                                                'Remove from favourites',
                                                                'Usuń z ulubionych',
                                                              )
                                                            : s.t(
                                                                'Add to favourites',
                                                                'Dodaj do ulubionych',
                                                              ))
                                                      : previewActionLabel(
                                                          action,
                                                          s,
                                                        ),
                                                ),
                                              ),
                                            ),
                                          if (overflowActions.isNotEmpty)
                                            const PopupMenuDivider(),
                                          PopupMenuItem<String>(
                                            value: 'share',
                                            child: ListTile(
                                              dense: true,
                                              contentPadding: EdgeInsets.zero,
                                              leading: const Icon(
                                                Icons.share_outlined,
                                              ),
                                              title: Text(
                                                s.t(
                                                  'Share link',
                                                  'Udostępnij link',
                                                ),
                                              ),
                                            ),
                                          ),
                                          PopupMenuItem<String>(
                                            value: 'playlist',
                                            child: ListTile(
                                              dense: true,
                                              contentPadding: EdgeInsets.zero,
                                              leading: const Icon(
                                                Icons.playlist_add,
                                              ),
                                              title: Text(
                                                s.t(
                                                  'Add to playlist',
                                                  'Dodaj do playlisty',
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (item.customSong != null)
                                            PopupMenuItem<String>(
                                              value: 'edit',
                                              child: ListTile(
                                                dense: true,
                                                contentPadding: EdgeInsets.zero,
                                                leading: const Icon(
                                                  Icons.edit_outlined,
                                                ),
                                                title: Text(
                                                  s.t(
                                                    'Edit song',
                                                    'Edytuj piosenkę',
                                                  ),
                                                ),
                                              ),
                                            ),
                                          if (item.publicSong != null)
                                            PopupMenuItem<String>(
                                              value: 'copy',
                                              child: ListTile(
                                                dense: true,
                                                contentPadding: EdgeInsets.zero,
                                                leading: const Icon(
                                                  Icons.copy_outlined,
                                                ),
                                                title: Text(
                                                  s.t(
                                                    'Save a personal copy',
                                                    'Zapisz własną kopię',
                                                  ),
                                                ),
                                              ),
                                            ),
                                          PopupMenuItem<String>(
                                            value: 'fullscreen',
                                            child: ListTile(
                                              dense: true,
                                              contentPadding: EdgeInsets.zero,
                                              leading: const Icon(
                                                Icons.fullscreen,
                                              ),
                                              title: Text(
                                                s.t(
                                                  'Fullscreen',
                                                  'Pełny ekran',
                                                ),
                                              ),
                                            ),
                                          ),
                                          PopupMenuItem<String>(
                                            value: 'info',
                                            child: ListTile(
                                              dense: true,
                                              contentPadding: EdgeInsets.zero,
                                              leading: const Icon(
                                                Icons.info_outline,
                                              ),
                                              title: Text(
                                                s.t(
                                                  'Song info',
                                                  'Informacje o piosence',
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                if (!_isFullscreen && versions.length > 1)
                  _VersionSwitcherBar(
                    versions: versions,
                    selectedIndex: _selectedVersionIndex.clamp(
                      0,
                      versions.length - 1,
                    ),
                    onSelected: (idx) {
                      setState(() => _selectedVersionIndex = idx);
                      _canvasController.resetScroll();
                      if (cast.isPresenter) {
                        unawaited(
                          ref
                              .read(castControllerProvider.notifier)
                              .presentSongItem(
                                item,
                                version: versions[idx],
                                transposition: _transposition,
                              ),
                        );
                      }
                    },
                  ),
                if (!_isFullscreen &&
                    strummingPattern != null &&
                    !strummingPattern.isEmpty)
                  StrummingBarWidget(pattern: strummingPattern),
                Expanded(
                  child: showSpectatorSlides
                      ? _SpectatorSlideView(
                          slideText: spectatorSlideText,
                          fontFamily: settings.fontFamily.fontFamily,
                          baseFontSize: _liveFontSize ?? settings.fontSize,
                          onSwitchToFullLyrics: () => setState(
                            () => _spectatorShowFullLyrics = true,
                          ),
                        )
                      : Stack(
                          children: [
                            LyricsCanvasWidget(
                              controller: _canvasController,
                              rawContent: rawContent,
                              separateTabs: version?.tabs,
                              sourceNotation: sourceNotation,
                              targetNotation: settings.chordsNotation,
                              displayStyle: settings.chordsDisplayStyle,
                              fontFamily: settings.fontFamily,
                              fontSize: _liveFontSize ?? settings.fontSize,
                              transposition: _transposition,
                              forceSharps: settings.forceSharpNotes,
                              trimWhitespaces: settings.trimWhitespaces,
                              horizontalScroll: settings.horizontalScroll,
                              showEyeFocus: settings.autoscrollShowEyeFocus,
                              slideWindowLines: presenterSlideLines > 0
                                  ? presenterSlideLines
                                  : null,
                              onFontSizeChanged: (nextSize) {
                                setState(() => _liveFontSize = nextSize);
                                _fontSizeSaver.schedule(nextSize);
                              },
                              onChordTap: (chordName) {
                                if (_autoscrollController.isRunning) {
                                  _autoscrollController.stop();
                                }
                                _openChordsSheet(initialChord: chordName);
                              },
                              onCanvasTap: () {
                                if (_autoscrollController.isRunning) {
                                  _autoscrollController.stop();
                                }
                              },
                              onCanvasDoubleTap: _toggleAutoscrollWithHud,
                              onManualScrollLines: (delta) {
                                _autoscrollController.onManualScroll(delta);
                                _broadcastPresenterScroll();
                              },
                              onHorizontalFling: (dir) {
                                if (_resolvePlaylistStep(dir) != null) {
                                  _openPlaylistSongStep(dir);
                                } else if (settings.swipeToRandomizeAgain) {
                                  _openAnotherRandomSong(item.ref);
                                }
                              },
                              onPipelineUpdated: (result) {
                                _lastPipelineResult = result;
                                final unique = result.uniqueChordNames.toList(
                                  growable: false,
                                );
                                final key = unique.isEmpty
                                    ? null
                                    : ChordNames.formatNoteName(
                                        settings.chordsNotation,
                                        result.detectedKey.baseMajorNote,
                                        minor: false,
                                      );
                                if (!mounted) return;
                                if (_detectedKeyLabel != key ||
                                    _uniqueChords.length != unique.length ||
                                    (_uniqueChords.isNotEmpty &&
                                        unique.isNotEmpty &&
                                        _uniqueChords.first != unique.first)) {
                                  setState(() {
                                    _uniqueChords = unique;
                                    _detectedKeyLabel = key;
                                  });
                                }
                              },
                            ),
                            if (spectatorSlideText != null &&
                                _spectatorShowFullLyrics)
                              Positioned(
                                top: 8,
                                right: 8,
                                child: ActionChip(
                                  avatar: const Icon(
                                    Icons.slideshow_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    s.t('Slides view', 'Widok slajdów'),
                                  ),
                                  onPressed: () => setState(
                                    () => _spectatorShowFullLyrics = false,
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                if (_activePanel == _DockedPanel.transpose)
                  TransposeDockedPanel(
                    transposition: _transposition,
                    detectedKeyLabel: _detectedKeyLabel,
                    onTransposeDelta: (d) =>
                        _applyTransposition(_transposition + d),
                    onReset: () => _applyTransposition(0),
                    onClose: () =>
                        setState(() => _activePanel = _DockedPanel.none),
                  )
                else if (_activePanel == _DockedPanel.autoscroll)
                  AutoscrollDockedPanel(
                    controller: _autoscrollController,
                    individualSpeedEnabled: settings.autoscrollIndividualSpeed,
                    onToggleIndividualSpeed: (enabled) {
                      unawaited(
                        ref
                            .read(libraryControllerProvider.notifier)
                            .updateSettings(
                              settings.copyWith(
                                autoscrollIndividualSpeed: enabled,
                              ),
                            ),
                      );
                      if (enabled) {
                        unawaited(
                          _persistSongTweak(
                            autoscrollSpeed: _autoscrollController.speed,
                          ),
                        );
                      }
                    },
                    onClose: () =>
                        setState(() => _activePanel = _DockedPanel.none),
                  )
                else if (_activePanel == _DockedPanel.cast)
                  CastDockedPanel(
                    onClose: () =>
                        setState(() => _activePanel = _DockedPanel.none),
                    onOpenHub: () => unawaited(context.push(AppRoutes.cast)),
                  )
                else if (!_isFullscreen &&
                    activePlaylist != null &&
                    activePlaylist.songs.length > 1 &&
                    activePlaylistIdx >= 0)
                  _PlaylistNavBar(
                    playlistName: activePlaylist.name,
                    currentIndex: activePlaylistIdx,
                    totalCount: activePlaylist.songs.length,
                    onPrevious: activePlaylistIdx > 0
                        ? () => _openPlaylistSongStep(-1)
                        : null,
                    onNext: activePlaylistIdx < activePlaylist.songs.length - 1
                        ? () => _openPlaylistSongStep(1)
                        : null,
                  ),
              ],
            ),
            if (_hudMessage != null)
              Positioned(
                left: 24,
                right: 24,
                bottom: 24,
                child: IgnorePointer(
                  child: Center(
                    child: Material(
                      color: colorScheme.inverseSurface.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(20),
                      elevation: 3,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Text(
                          _hudMessage!,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: colorScheme.onInverseSurface),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_isFullscreen)
              Positioned(
                top: 12,
                right: 12,
                child: SafeArea(
                  child: IconButton.filledTonal(
                    tooltip: s.t('Exit fullscreen', 'Wyjdź z pełnego ekranu'),
                    icon: const Icon(Icons.fullscreen_exit),
                    onPressed: () => setState(() => _isFullscreen = false),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBarActionButton(
    PreviewTopBarAction action,
    SongListItem item,
    bool isFav,
  ) {
    final s = AppStrings.of(context);
    final selectedBg = Colors.white.withValues(alpha: 0.22);
    const activeAccent = Color(0xFFFFD54F);

    if (action == PreviewTopBarAction.transpose) {
      final isOpen = _activePanel == _DockedPanel.transpose;
      return IconButton(
        tooltip: s.t('Transpose', 'Transpozycja'),
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: isOpen ? selectedBg : null,
        ),
        isSelected: isOpen,
        icon: Badge(
          isLabelVisible: _transposition != 0,
          label: Text(
            _transposition > 0 ? '+$_transposition' : '$_transposition',
          ),
          child: const Icon(Icons.tune),
        ),
        onPressed: () => _triggerAction(action, item),
      );
    }

    if (action == PreviewTopBarAction.autoscroll) {
      return ListenableBuilder(
        listenable: _autoscrollController,
        builder: (context, _) {
          final running = _autoscrollController.isRunning;
          final isOpen = _activePanel == _DockedPanel.autoscroll;
          return IconButton(
            tooltip: s.t('Autoscroll', 'Autoprzewijanie'),
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              foregroundColor: running ? activeAccent : Colors.white,
              backgroundColor: (isOpen || running) ? selectedBg : null,
            ),
            isSelected: isOpen || running,
            icon: Icon(
              running ? Icons.pause_circle_filled : Icons.speed_outlined,
            ),
            onPressed: () => _triggerAction(action, item),
          );
        },
      );
    }

    return IconButton(
      tooltip: action == PreviewTopBarAction.favourite
          ? (isFav
                ? s.t('Remove from favourites', 'Usuń z ulubionych')
                : s.t('Add to favourites', 'Dodaj do ulubionych'))
          : previewActionLabel(action, s),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        foregroundColor:
            action == PreviewTopBarAction.favourite && isFav
                ? activeAccent
                : Colors.white,
      ),
      icon: Icon(_actionIcon(action, isFav)),
      onPressed: () => _triggerAction(action, item),
    );
  }

  IconData _actionIcon(PreviewTopBarAction action, bool isFav) {
    return switch (action) {
      PreviewTopBarAction.transpose => Icons.tune,
      PreviewTopBarAction.autoscroll => Icons.speed_outlined,
      PreviewTopBarAction.chordDiagrams => Icons.grid_on,
      PreviewTopBarAction.quickSettings => Icons.display_settings_outlined,
      PreviewTopBarAction.favourite => isFav ? Icons.star : Icons.star_outline,
      PreviewTopBarAction.randomSong => Icons.shuffle,
      PreviewTopBarAction.cast => Icons.cast_outlined,
    };
  }
}

class _SpectatorSlideView extends StatelessWidget {
  const _SpectatorSlideView({
    required this.slideText,
    required this.fontFamily,
    required this.baseFontSize,
    required this.onSwitchToFullLyrics,
  });

  final String slideText;
  final String fontFamily;
  final double baseFontSize;
  final VoidCallback onSwitchToFullLyrics;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final slideSize = (baseFontSize * 1.35).clamp(22.0, 44.0);

    return Stack(
      children: [
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                slideText,
                key: ValueKey(slideText),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontSize: slideSize,
                  height: 1.45,
                  fontWeight: FontWeight.w500,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: ActionChip(
            avatar: const Icon(Icons.article_outlined, size: 16),
            label: Text(s.t('Full lyrics', 'Pełny tekst')),
            onPressed: onSwitchToFullLyrics,
          ),
        ),
      ],
    );
  }
}

class _VersionSwitcherBar extends StatelessWidget {
  const _VersionSwitcherBar({
    required this.versions,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<SongVersion> versions;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerLow,
      child: SizedBox(
        height: 44,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          itemCount: versions.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final v = versions[index];
            final parts = <String>[
              'v${v.versionNumber}',
              if (v.key != null && v.key!.isNotEmpty) v.key!,
              if (v.language != null && v.language!.isNotEmpty)
                v.language!.toUpperCase(),
              if (v.tabs != null && v.tabs!.isNotEmpty) 'TAB',
            ];
            return ChoiceChip(
              label: Text(parts.join(' · ')),
              selected: index == selectedIndex,
              onSelected: (_) => onSelected(index),
            );
          },
        ),
      ),
    );
  }
}

class _PlaylistNavBar extends StatelessWidget {
  const _PlaylistNavBar({
    required this.playlistName,
    required this.currentIndex,
    required this.totalCount,
    this.onPrevious,
    this.onNext,
  });

  final String playlistName;
  final int currentIndex;
  final int totalCount;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHigh,
      elevation: 2,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              IconButton(
                tooltip: s.t(
                  'Previous song in playlist',
                  'Poprzednia piosenka na playliście',
                ),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_previous),
                onPressed: onPrevious,
              ),
              Expanded(
                child: Text(
                  '$playlistName · ${currentIndex + 1} / $totalCount',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                tooltip: s.t(
                  'Next song in playlist',
                  'Następna piosenka na playliście',
                ),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_next),
                onPressed: onNext,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
