import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../core/storage/storage_providers.dart';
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
  });

  final String songId;
  final bool isCustom;
  final bool isCastLive;

  @override
  ConsumerState<SongPreviewScreen> createState() => _SongPreviewScreenState();
}

class _SongPreviewScreenState extends ConsumerState<SongPreviewScreen> {
  final LyricsCanvasController _canvasController = LyricsCanvasController();
  late final AutoscrollController _autoscrollController;
  final FocusNode _keyboardFocusNode = FocusNode();
  StreamSubscription<PlatformEvent>? _platformEventSub;
  PlatformBridge? _platformBridge;

  int _transposition = 0;
  int _selectedVersionIndex = 0;
  bool _isFullscreen = false;
  _DockedPanel _activePanel = _DockedPanel.none;
  List<String> _uniqueChords = const [];
  String? _detectedKeyLabel;
  bool _presenterBroadcastedInitial = false;
  double _lastAppliedCastScrollStart = -1;

  SongRef get _songRef =>
      SongRef(songId: widget.songId, isCustom: widget.isCustom);

  @override
  void initState() {
    super.initState();
    final settings = ref.read(libraryControllerProvider).settings;
    if (widget.isCastLive) {
      _activePanel = _DockedPanel.cast;
    }
    _autoscrollController = AutoscrollController(
      viewport: _canvasController,
      initialSpeed: settings.autoscrollSpeed,
      autoSpeedAdjustment: settings.autoscrollSpeedAutoAdjustment,
      volumeKeysSpeedControl: settings.autoscrollSpeedVolumeKeys,
      forwardNextSong: settings.autoscrollForwardNextSong,
      onSpeedChanged: _handleAutoscrollSpeedChanged,
    );
    _autoscrollController.addListener(_syncEyeFocusToCanvas);
    if (!widget.isCastLive) {
      unawaited(_loadSongTweaks());
    }
    _attachPlatformHardware(settings);
  }

  void _attachPlatformHardware(AppSettings settings) {
    final bridge = ref.read(platformBridgeProvider);
    _platformBridge = bridge;
    if (settings.keepScreenOn) {
      unawaited(bridge.setWakeLock(true));
    }
    if (settings.autoscrollSpeedVolumeKeys) {
      unawaited(bridge.setVolumeKeyIntercept(true));
    }
    if (settings.mediaButtonBehaviour != MediaButtonBehaviour.doNothing) {
      unawaited(bridge.setMediaButtonIntercept(true));
    }
    _platformEventSub = bridge.events.listen(_handlePlatformEvent);
  }

  void _handlePlatformEvent(PlatformEvent event) {
    if (!mounted) return;
    final settings = ref.read(libraryControllerProvider).settings;
    switch (event.type) {
      case PlatformEventType.volumeUp:
        if (settings.autoscrollSpeedVolumeKeys) {
          _autoscrollController.onVolumeUp();
        }
      case PlatformEventType.volumeDown:
        if (settings.autoscrollSpeedVolumeKeys) {
          _autoscrollController.onVolumeDown();
        }
      case PlatformEventType.mediaPlayPause:
        _handleMediaButtonPress(settings.mediaButtonBehaviour);
      case PlatformEventType.mediaNext:
        if (settings.mediaButtonBehaviour != MediaButtonBehaviour.doNothing) {
          _openAnotherRandomSong(_songRef);
        }
      case PlatformEventType.mediaPrevious:
        if (settings.mediaButtonBehaviour != MediaButtonBehaviour.doNothing) {
          _canvasController.resetScroll();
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
        _openAnotherRandomSong(_songRef);
      case MediaButtonBehaviour.scrollDown:
        if (_autoscrollController.isRunning) {
          _autoscrollController.toggle();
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
          _openAnotherRandomSong(_songRef);
        }
    }
  }

  void _syncEyeFocusToCanvas() {
    _canvasController.setEyeFocusLines(_autoscrollController.eyeFocusLines);
  }

  Future<void> _loadSongTweaks() async {
    final userStore = ref.read(userDataStoreProvider);
    final settings = ref.read(libraryControllerProvider).settings;
    final tweak = await userStore.getTweak(_songRef);
    if (!mounted) return;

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

  void _applyTransposition(int next) {
    final normalized = next % 12;
    setState(() => _transposition = normalized);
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
      _autoscrollController.toggle();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (_autoscrollController.isRunning) {
        _autoscrollController.onVolumeUp();
      } else {
        _canvasController.scrollByPixels(
          dy: _canvasController.lineHeightPx * 3,
        );
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (_autoscrollController.isRunning) {
        _autoscrollController.onVolumeDown();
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
    unawaited(_platformEventSub?.cancel());
    final bridge = _platformBridge;
    if (bridge != null) {
      unawaited(bridge.setWakeLock(false));
      unawaited(bridge.setVolumeKeyIntercept(false));
      unawaited(bridge.setMediaButtonIntercept(false));
    }
    _autoscrollController.removeListener(_syncEyeFocusToCanvas);
    _autoscrollController.dispose();
    _canvasController.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    final cast = ref.watch(castControllerProvider);
    final settings = library.settings;

    // Keep autoscroll toggles synced with live settings.
    _autoscrollController.autoSpeedAdjustment =
        settings.autoscrollSpeedAutoAdjustment;
    _autoscrollController.volumeKeysSpeedControl =
        settings.autoscrollSpeedVolumeKeys;
    _autoscrollController.forwardNextSong = settings.autoscrollForwardNextSong;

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
              () => _transposition = cast.session!.songTransposition! % 12,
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
        appBar: AppBar(title: Text(widget.isCastLive ? 'SongCast' : 'Song')),
        body: Center(
          child: Text(
            widget.isCastLive
                ? 'Waiting for the presenter to select a song...'
                : 'Song not found in local catalog.',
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
    final colorScheme = Theme.of(context).colorScheme;

    final pinnedActions = settings.previewTopBarActions.take(4).toList();
    final overflowActions = PreviewTopBarAction.values
        .where((a) => !pinnedActions.contains(a))
        .toList();

    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        appBar: _isFullscreen
            ? null
            : AppBar(
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (item.artistDisplay.isNotEmpty)
                      Text(
                        item.artistDisplay,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
                actions: [
                  for (final action in pinnedActions)
                    _buildTopBarActionButton(action, item, isFav),
                  PopupMenuButton<String>(
                    tooltip: 'More options',
                    onSelected: (choice) {
                      if (choice == 'fullscreen') {
                        setState(() => _isFullscreen = true);
                      } else if (choice == 'info') {
                        unawaited(showSongDetailsDialog(context, item));
                      } else if (choice == 'playlist') {
                        unawaited(
                          showAddToPlaylistDialog(context, ref, item.ref),
                        );
                      } else if (choice == 'share') {
                        unawaited(showShareSongDialog(context, ref, item));
                      } else if (choice == 'edit' && item.customSong != null) {
                        unawaited(
                          context.push(
                            '${AppRoutes.editor}/${Uri.encodeComponent(item.customSong!.id)}',
                          ),
                        );
                      } else if (choice == 'copy' && item.publicSong != null) {
                        unawaited(
                          ref
                              .read(libraryControllerProvider.notifier)
                              .copyPublicSongToCustom(item.publicSong!)
                              .then((_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Saved "${item.title}" to My Songs',
                                      ),
                                    ),
                                  );
                                }
                              }),
                        );
                      } else {
                        final parsed = PreviewTopBarAction.fromId(choice);
                        if (parsed != null) _triggerAction(parsed, item);
                      }
                    },
                    itemBuilder: (context) => [
                      for (final action in overflowActions)
                        PopupMenuItem<String>(
                          value: action.id,
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(_actionIcon(action, isFav)),
                            title: Text(
                              action == PreviewTopBarAction.favourite
                                  ? (isFav
                                        ? 'Remove from favourites'
                                        : 'Add to favourites')
                                  : previewActionLabel(action),
                            ),
                          ),
                        ),
                      const PopupMenuDivider(),
                      const PopupMenuItem<String>(
                        value: 'share',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.share_outlined),
                          title: Text('Share link'),
                        ),
                      ),
                      const PopupMenuItem<String>(
                        value: 'playlist',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.playlist_add),
                          title: Text('Add to playlist'),
                        ),
                      ),
                      if (item.customSong != null)
                        const PopupMenuItem<String>(
                          value: 'edit',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.edit_outlined),
                            title: Text('Edit song'),
                          ),
                        ),
                      if (item.publicSong != null)
                        const PopupMenuItem<String>(
                          value: 'copy',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.copy_outlined),
                            title: Text('Save a personal copy'),
                          ),
                        ),
                      const PopupMenuItem<String>(
                        value: 'fullscreen',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.fullscreen),
                          title: Text('Fullscreen'),
                        ),
                      ),
                      const PopupMenuItem<String>(
                        value: 'info',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.info_outline),
                          title: Text('Song info'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
        body: Stack(
          children: [
            Column(
              children: [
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
                    },
                  ),
                if (!_isFullscreen &&
                    strummingPattern != null &&
                    !strummingPattern.isEmpty)
                  StrummingBarWidget(pattern: strummingPattern),
                Expanded(
                  child: LyricsCanvasWidget(
                    controller: _canvasController,
                    rawContent: rawContent,
                    separateTabs: version?.tabs,
                    sourceNotation: sourceNotation,
                    targetNotation: settings.chordsNotation,
                    displayStyle: settings.chordsDisplayStyle,
                    fontFamily: settings.fontFamily,
                    fontSize: settings.fontSize,
                    transposition: _transposition,
                    forceSharps: settings.forceSharpNotes,
                    horizontalScroll: settings.horizontalScroll,
                    showEyeFocus: settings.autoscrollShowEyeFocus,
                    onFontSizeChanged: (nextSize) {
                      unawaited(
                        ref
                            .read(libraryControllerProvider.notifier)
                            .updateSettings(
                              settings.copyWith(fontSize: nextSize),
                            ),
                      );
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
                    onCanvasDoubleTap: _autoscrollController.toggle,
                    onManualScrollLines: (delta) {
                      _autoscrollController.onManualScroll(delta);
                      if (cast.isPresenter &&
                          _canvasController.lineHeightPx > 0) {
                        final startLines =
                            _canvasController.scrollY /
                            _canvasController.lineHeightPx;
                        final visibleLines =
                            _canvasController.viewportHeightPx /
                            _canvasController.lineHeightPx;
                        ref
                            .read(castControllerProvider.notifier)
                            .broadcastScrollThrottled(
                              viewStartLines: startLines,
                              viewEndLines: startLines + visibleLines,
                            );
                      }
                    },
                    onHorizontalFling: settings.swipeToRandomizeAgain
                        ? (_) => _openAnotherRandomSong(item.ref)
                        : null,
                    onPipelineUpdated: (result) {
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
                  ),
              ],
            ),
            if (_isFullscreen)
              Positioned(
                top: 12,
                right: 12,
                child: SafeArea(
                  child: IconButton.filledTonal(
                    tooltip: 'Exit fullscreen',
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
    final colorScheme = Theme.of(context).colorScheme;

    if (action == PreviewTopBarAction.transpose) {
      final isOpen = _activePanel == _DockedPanel.transpose;
      return IconButton(
        tooltip: 'Transpose',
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
            tooltip: 'Autoscroll',
            isSelected: isOpen || running,
            icon: Icon(
              running ? Icons.pause_circle_filled : Icons.swap_vert,
              color: running ? colorScheme.primary : null,
            ),
            onPressed: () => _triggerAction(action, item),
          );
        },
      );
    }

    return IconButton(
      tooltip: action == PreviewTopBarAction.favourite
          ? (isFav ? 'Remove from favourites' : 'Add to favourites')
          : previewActionLabel(action),
      icon: Icon(_actionIcon(action, isFav)),
      onPressed: () => _triggerAction(action, item),
    );
  }

  IconData _actionIcon(PreviewTopBarAction action, bool isFav) {
    return switch (action) {
      PreviewTopBarAction.transpose => Icons.tune,
      PreviewTopBarAction.autoscroll => Icons.swap_vert,
      PreviewTopBarAction.chordDiagrams => Icons.grid_view_outlined,
      PreviewTopBarAction.quickSettings => Icons.display_settings_outlined,
      PreviewTopBarAction.favourite => isFav ? Icons.star : Icons.star_outline,
      PreviewTopBarAction.randomSong => Icons.shuffle,
      PreviewTopBarAction.cast => Icons.cast_outlined,
    };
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
