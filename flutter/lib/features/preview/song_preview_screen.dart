import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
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
import '../../core/storage/user_data_store.dart';
import '../../l10n/app_strings.dart';
import '../../platform/chord_audio.dart';
import '../../platform/platform_bridge.dart';
import '../account/account_screens.dart';
import '../admin/admin_service.dart';
import '../admin/admin_song_editor_screen.dart';
import '../cast/cast_controller.dart';
import '../cast/cast_preview_bar.dart';
import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';
import '../settings/app_rating_sheet.dart';
import '../shares/share_screens.dart';
import '../shares/share_service.dart';
import 'autoscroll_controller.dart';
import 'chord_diagrams_screen.dart';
import 'lyrics_canvas.dart';
import 'preview_panels.dart';
import 'strumming_bar.dart';

enum _DockedPanel { none, transpose, autoscroll, cast }

/// Formats the song's display key label from the transposed lyrics pipeline
/// result. When [ArrangedLyricsResult.isOfficialKey] is true (official key
/// integer `0..11` in song metadata), returns the major / relative-minor pair
/// (e.g. `C / Am`); otherwise auto-detects major vs relative minor from chords.
String? detectDisplayKeyLabel(
  ArrangedLyricsResult result, {
  required ChordsNotation notation,
  required bool forceSharps,
}) {
  if (result.isOfficialKey) {
    return ChordNames.formatMajorKeyPair(
      notation,
      result.detectedKey,
      forceSharps: forceSharps,
    );
  }
  if (result.uniqueChordNames.isEmpty) return null;
  final key = result.detectedKey;
  final minorDominantPc = moveNote(key.submediant, 7);

  var majorScore = 0;
  var minorScore = 0;
  Chord? firstChord;
  Chord? lastChord;

  for (final line in result.transposed.lines) {
    if (line.isTab) continue;
    for (final frag in line.fragments) {
      if (frag.type != LyricsTextType.chords) continue;
      for (final cf in frag.chordFragments) {
        final chord = cf.type == ChordFragmentType.singleChord
            ? cf.singleChord
            : (cf.type == ChordFragmentType.compoundChord
                  ? cf.compoundChord?.chord1
                  : null);
        if (chord == null) continue;
        firstChord ??= chord;
        lastChord = chord;
        if (chord.noteIndex == key.tonic && !chord.minor) {
          majorScore += 2;
        } else if (chord.noteIndex == key.submediant && chord.minor) {
          minorScore += 2;
        } else if (chord.noteIndex == minorDominantPc && !chord.minor) {
          minorScore += 3;
        }
      }
    }
  }

  if (firstChord != null) {
    if (firstChord.noteIndex == key.tonic && !firstChord.minor) {
      majorScore += 3;
    } else if (firstChord.noteIndex == key.submediant && firstChord.minor) {
      minorScore += 3;
    }
  }
  if (lastChord != null) {
    if (lastChord.noteIndex == key.tonic && !lastChord.minor) {
      majorScore += 4;
    } else if (lastChord.noteIndex == key.submediant && lastChord.minor) {
      minorScore += 4;
    }
  }

  final isMinor = minorScore > majorScore;
  final baseNote = isMinor ? key.baseMinorNote : key.baseMajorNote;
  final keyNote = forceSharps ? convertToSharp(baseNote, notation) : baseNote;
  return ChordNames.formatNoteName(notation, keyNote, minor: isMinor);
}

class _BridgeLeaseCounts {
  int wakeLock = 0;
  int volumeIntercept = 0;
  int mediaIntercept = 0;
}

final Expando<_BridgeLeaseCounts> _previewHardwareLeases =
    Expando<_BridgeLeaseCounts>('previewHardwareLeases');

_BridgeLeaseCounts _leaseCountsFor(PlatformBridge bridge) {
  return _previewHardwareLeases[bridge] ??= _BridgeLeaseCounts();
}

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
    this.ephemeralSong,
    this.ephemeralPlaylist,
    this.ephemeralPlaylistIndex,
    this.onSelectEphemeralIndex,
    this.onBackOverride,
  });

  final String songId;
  final bool isCustom;
  final bool isCastLive;
  final String? playlistId;
  final int? playlistIndex;
  final CustomSong? ephemeralSong;
  final ResolvedSharedPlaylist? ephemeralPlaylist;
  final int? ephemeralPlaylistIndex;
  final ValueChanged<int>? onSelectEphemeralIndex;
  final VoidCallback? onBackOverride;

  bool get isEphemeral => ephemeralSong != null;

  @override
  ConsumerState<SongPreviewScreen> createState() => _SongPreviewScreenState();
}

class _SongPreviewScreenState extends ConsumerState<SongPreviewScreen> {
  final LyricsCanvasController _canvasController = LyricsCanvasController();
  late final AutoscrollController _autoscrollController;
  late final LibraryController _libraryController;
  late final UserDataStore _userDataStore;
  late final DebouncedSaver<double> _fontSizeSaver;
  late final DebouncedSaver<({SongRef ref, double speed})> _speedSaver;
  final FocusNode _keyboardFocusNode = FocusNode();
  StreamSubscription<PlatformEvent>? _platformEventSub;
  PlatformBridge? _platformBridge;
  Timer? _hudTimer;
  Timer? _appliedPrefsTimer;
  Future<void> _tweakWriteQueue = Future<void>.value();

  int _transposition = 0;
  int? _userCapo;
  double? _savedCustomSpeed;
  int _selectedVersionIndex = 0;
  bool _isFullscreen = false;
  _DockedPanel _activePanel = _DockedPanel.none;
  List<String> _uniqueChords = const [];
  String? _detectedKeyLabel;
  bool _isOfficialKey = false;
  ArrangedLyricsResult? _lastPipelineResult;
  bool _presenterBroadcastedInitial = false;
  double _lastObservedCanvasScrollY = 0;
  double _lastAppliedCastScrollStart = -1;
  String? _lastCastSongId;
  bool _spectatorShowFullLyrics = false;
  bool _spectatorScrollPaused = false;
  String? _hudMessage;
  String? _appliedPrefsBanner;
  bool _autostartTriggered = false;
  bool _userEditedTransposition = false;
  bool _userEditedCapo = false;
  bool _userEditedSpeed = false;
  int _loadGeneration = 0;
  double? _liveFontSize;
  double? _lastSettingsFontSize;
  late AppSettings _latestSettings;
  bool _heldWakeLock = false;
  bool _heldVolumeIntercept = false;
  bool _heldMediaIntercept = false;

  SongRef get _songRef =>
      SongRef(songId: widget.songId, isCustom: widget.isCustom);

  @override
  void initState() {
    super.initState();
    _libraryController = ref.read(libraryControllerProvider.notifier);
    _userDataStore = ref.read(userDataStoreProvider);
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
    _speedSaver = DebouncedSaver<({SongRef ref, double speed})>(
      delay: const Duration(milliseconds: 350),
      onSave: (payload) async {
        final current = mounted
            ? ref.read(libraryControllerProvider).settings
            : _latestSettings;
        if ((current.autoscrollSpeed - payload.speed).abs() >= 1e-4) {
          await _libraryController.updateSettings(
            current.copyWith(autoscrollSpeed: payload.speed),
          );
        }
        if (current.autoscrollIndividualSpeed &&
            !widget.isCastLive &&
            !widget.isEphemeral) {
          await _persistSongTweak(
            songRef: payload.ref,
            autoscrollSpeed: payload.speed,
          );
        }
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
    if (!widget.isCastLive && !widget.isEphemeral) {
      unawaited(_loadSongTweaks());
    }
    _attachPlatformHardware(settings);
  }

  @override
  void didUpdateWidget(covariant SongPreviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songId != widget.songId ||
        oldWidget.isCustom != widget.isCustom ||
        oldWidget.isCastLive != widget.isCastLive ||
        oldWidget.ephemeralSong?.id != widget.ephemeralSong?.id ||
        oldWidget.ephemeralPlaylistIndex != widget.ephemeralPlaylistIndex) {
      unawaited(_speedSaver.flush());
      _autoscrollController.stop();
      _canvasController.resetScroll();
      _appliedPrefsTimer?.cancel();
      _appliedPrefsBanner = null;
      _transposition = 0;
      _userCapo = null;
      _savedCustomSpeed = null;
      _selectedVersionIndex = 0;
      _uniqueChords = const [];
      _detectedKeyLabel = null;
      _isOfficialKey = false;
      _lastPipelineResult = null;
      _presenterBroadcastedInitial = false;
      _lastAppliedCastScrollStart = -1;
      _lastCastSongId = null;
      _spectatorShowFullLyrics = false;
      _spectatorScrollPaused = false;
      _autostartTriggered = false;
      _userEditedTransposition = false;
      _userEditedCapo = false;
      _userEditedSpeed = false;
      _loadGeneration++;
      _activePanel = widget.isCastLive ? _DockedPanel.cast : _DockedPanel.none;
      final settings = ref.read(libraryControllerProvider).settings;
      _autoscrollController.setSpeed(
        settings.autoscrollSpeed,
        notifyPersistence: false,
      );
      if (!widget.isCastLive && !widget.isEphemeral) {
        unawaited(_loadSongTweaks());
      }
    } else if (oldWidget.playlistId != widget.playlistId ||
        oldWidget.playlistIndex != widget.playlistIndex) {
      _presenterBroadcastedInitial = false;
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

  Future<void> _stepCastPlaylistTrack(int delta) async {
    final notifier = ref.read(castControllerProvider.notifier);
    if (delta < 0) {
      await notifier.previousTrack();
    } else {
      await notifier.nextTrack();
    }
    if (!mounted) return;
    if (!widget.isCastLive) {
      context.pushReplacement('${AppRoutes.song}/cast/live');
    }
  }

  void _setFullscreen(bool enabled) {
    if (_isFullscreen == enabled) return;
    setState(() {
      _isFullscreen = enabled;
      if (enabled) {
        _activePanel = _DockedPanel.none;
      }
    });
    if (!kIsWeb) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          enabled ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ),
      );
    }
  }

  void _openPlaylistSongAt(Playlist playlist, int targetIndex) {
    if (targetIndex < 0 || targetIndex >= playlist.songs.length) return;
    final targetRef = playlist.songs[targetIndex];
    _autoscrollController.stop();
    unawaited(_platformEventSub?.cancel());
    _platformEventSub = null;
    unawaited(
      ref.read(libraryControllerProvider.notifier).recordSongOpen(targetRef),
    );
    context.pushReplacement(
      songPreviewPath(
        targetRef,
        playlistId: playlist.id,
        playlistIndex: targetIndex,
      ),
    );
  }

  void _openPlaylistSongStep(int delta) {
    final step = _resolvePlaylistStep(delta);
    if (step == null) return;
    _openPlaylistSongAt(step.playlist, step.targetIndex);
  }

  Future<void> _showPlaylistSetlistSheet(
    Playlist playlist,
    int currentIndex,
    LibraryState library,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final s = AppStrings.of(sheetContext);
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          minChildSize: 0.35,
          maxChildSize: 0.85,
          builder: (context, scrollController) {
            return SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.queue_music,
                          size: 20,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            playlist.name,
                            style: Theme.of(context).textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '${currentIndex + 1} / ${playlist.songs.length}',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: playlist.songs.length,
                      itemBuilder: (context, index) {
                        final songRef = playlist.songs[index];
                        final resolved = library.resolveRef(songRef);
                        final isCurrent = index == currentIndex;
                        return ListTile(
                          selected: isCurrent,
                          selectedTileColor: colorScheme.primaryContainer
                              .withValues(alpha: 0.35),
                          leading: SizedBox(
                            width: 28,
                            child: Center(
                              child: isCurrent
                                  ? Icon(
                                      Icons.play_arrow,
                                      size: 20,
                                      color: colorScheme.primary,
                                    )
                                  : Text(
                                      '${index + 1}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                            ),
                          ),
                          title: Text(
                            resolved?.title ??
                                s.t('Unknown song', 'Nieznana piosenka'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: isCurrent
                                ? const TextStyle(fontWeight: FontWeight.w600)
                                : null,
                          ),
                          subtitle:
                              (resolved != null &&
                                  resolved.artistDisplay.isNotEmpty)
                              ? Text(
                                  resolved.artistDisplay,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            if (!isCurrent) {
                              _openPlaylistSongAt(playlist, index);
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showEphemeralSetlistSheet(
    ResolvedSharedPlaylist playlist,
    List<int> availableIndices,
    int currentRawIndex,
  ) async {
    final currentPos = availableIndices.indexOf(currentRawIndex);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          minChildSize: 0.35,
          maxChildSize: 0.85,
          builder: (context, scrollController) {
            return SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.queue_music,
                          size: 20,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            playlist.name,
                            style: Theme.of(context).textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '${currentPos + 1} / ${availableIndices.length}',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: availableIndices.length,
                      itemBuilder: (context, pos) {
                        final rawIdx = availableIndices[pos];
                        final song = playlist.entries[rawIdx].song!;
                        final isCurrent = rawIdx == currentRawIndex;
                        return ListTile(
                          selected: isCurrent,
                          selectedTileColor: colorScheme.primaryContainer
                              .withValues(alpha: 0.35),
                          leading: SizedBox(
                            width: 28,
                            child: Center(
                              child: isCurrent
                                  ? Icon(
                                      Icons.play_arrow,
                                      size: 20,
                                      color: colorScheme.primary,
                                    )
                                  : Text(
                                      '${pos + 1}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                            ),
                          ),
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: isCurrent
                                ? const TextStyle(fontWeight: FontWeight.w600)
                                : null,
                          ),
                          subtitle: song.artistDisplay.isNotEmpty
                              ? Text(
                                  song.artistDisplay,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            if (!isCurrent) {
                              widget.onSelectEphemeralIndex?.call(rawIdx);
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  int? _resolveNextEphemeralIndex() {
    final playlist = widget.ephemeralPlaylist;
    final currentIdx = widget.ephemeralPlaylistIndex;
    if (playlist == null || currentIdx == null) return null;
    for (var i = currentIdx + 1; i < playlist.entries.length; i++) {
      if (!playlist.entries[i].unavailable && playlist.entries[i].song != null) {
        return i;
      }
    }
    return null;
  }

  void _openNextPlaylistSong() {
    if (_resolvePlaylistStep(1) != null) {
      _openPlaylistSongStep(1);
    } else {
      final nextEph = _resolveNextEphemeralIndex();
      if (nextEph != null && widget.onSelectEphemeralIndex != null) {
        widget.onSelectEphemeralIndex!(nextEph);
      } else {
        _openAnotherRandomSong(_songRef);
      }
    }
  }

  void _toggleAutoscrollWithHud() {
    final s = AppStrings.of(context);
    final wasRunning = _autoscrollController.isRunning;
    _autoscrollController.toggle();
    if (wasRunning) {
      _showHudMessage(s.t('Autoscroll paused', 'Autoprzewijanie wstrzymane'));
    } else if (_autoscrollController.isRunning) {
      unawaited(
        _libraryController.recordRatingMilestone(
          RatingMilestones.transposeOrAutoscroll,
        ),
      );
      _showHudMessage(
        s.t('Autoscroll started', 'Autoprzewijanie uruchomione'),
      );
    }
  }

  void _showAutoscrollActionHud(AutoscrollPhase prevPhase) {
    final s = AppStrings.of(context);
    final nextPhase = _autoscrollController.phase;
    if (nextPhase == AutoscrollPhase.off) {
      if (prevPhase != AutoscrollPhase.off) {
        _showHudMessage(
          s.t('Autoscroll paused', 'Autoprzewijanie wstrzymane'),
        );
      }
    } else if (prevPhase == AutoscrollPhase.off ||
        (prevPhase == AutoscrollPhase.waiting &&
            nextPhase == AutoscrollPhase.scrolling)) {
      _showHudMessage(
        s.t('Autoscroll started', 'Autoprzewijanie uruchomione'),
      );
    } else if (nextPhase == AutoscrollPhase.scrolling ||
        nextPhase == AutoscrollPhase.ending) {
      _showHudMessage(
        s.t(
          'Speed: ${_autoscrollController.speed.toStringAsFixed(2)}',
          'Prędkość: ${_autoscrollController.speed.toStringAsFixed(2)}',
        ),
      );
    }
  }

  void _scrollManuallyByLines(double lines) {
    final lineHeight = _canvasController.lineHeightPx;
    if (lineHeight <= 0) return;
    final beforeY = _canvasController.scrollY;
    _canvasController.scrollByPixels(dy: lineHeight * lines);
    final actualDy = _canvasController.scrollY - beforeY;
    if (actualDy.abs() > 0.01) {
      if (_autoscrollController.isRunning) {
        _autoscrollController.onManualScroll(actualDy / lineHeight);
      }
      _broadcastPresenterScroll();
    }
  }

  void _attachPlatformHardware(AppSettings settings) {
    final bridge = ref.read(platformBridgeProvider);
    _platformBridge = bridge;
    _syncPlatformHardware(settings);
    _platformEventSub = bridge.events.listen(_handlePlatformEvent);
  }

  void _syncPlatformHardware(AppSettings settings) {
    final bridge = _platformBridge;
    if (bridge == null) return;
    final counts = _leaseCountsFor(bridge);

    final wantWake = settings.keepScreenOn;
    if (wantWake != _heldWakeLock) {
      _heldWakeLock = wantWake;
      if (wantWake) {
        counts.wakeLock++;
        if (counts.wakeLock == 1) {
          unawaited(bridge.setWakeLock(true));
        }
      } else {
        counts.wakeLock = math.max(0, counts.wakeLock - 1);
        if (counts.wakeLock == 0) {
          unawaited(bridge.setWakeLock(false));
        }
      }
    }

    final wantVol = settings.autoscrollSpeedVolumeKeys;
    if (wantVol != _heldVolumeIntercept) {
      _heldVolumeIntercept = wantVol;
      if (wantVol) {
        counts.volumeIntercept++;
        if (counts.volumeIntercept == 1) {
          unawaited(bridge.setVolumeKeyIntercept(true));
        }
      } else {
        counts.volumeIntercept = math.max(0, counts.volumeIntercept - 1);
        if (counts.volumeIntercept == 0) {
          unawaited(bridge.setVolumeKeyIntercept(false));
        }
      }
    }

    final wantMedia =
        settings.mediaButtonBehaviour != MediaButtonBehaviour.doNothing;
    if (wantMedia != _heldMediaIntercept) {
      _heldMediaIntercept = wantMedia;
      if (wantMedia) {
        counts.mediaIntercept++;
        if (counts.mediaIntercept == 1) {
          unawaited(bridge.setMediaButtonIntercept(true));
        }
      } else {
        counts.mediaIntercept = math.max(0, counts.mediaIntercept - 1);
        if (counts.mediaIntercept == 0) {
          unawaited(bridge.setMediaButtonIntercept(false));
        }
      }
    }
  }

  void _releasePlatformHardware() {
    final bridge = _platformBridge;
    if (bridge == null) return;
    final counts = _leaseCountsFor(bridge);
    if (_heldWakeLock) {
      _heldWakeLock = false;
      counts.wakeLock = math.max(0, counts.wakeLock - 1);
      if (counts.wakeLock == 0) {
        unawaited(bridge.setWakeLock(false));
      }
    }
    if (_heldVolumeIntercept) {
      _heldVolumeIntercept = false;
      counts.volumeIntercept = math.max(0, counts.volumeIntercept - 1);
      if (counts.volumeIntercept == 0) {
        unawaited(bridge.setVolumeKeyIntercept(false));
      }
    }
    if (_heldMediaIntercept) {
      _heldMediaIntercept = false;
      counts.mediaIntercept = math.max(0, counts.mediaIntercept - 1);
      if (counts.mediaIntercept == 0) {
        unawaited(bridge.setMediaButtonIntercept(false));
      }
    }
  }

  void _handlePlatformEvent(PlatformEvent event) {
    if (!mounted) return;
    final settings = ref.read(libraryControllerProvider).settings;
    switch (event.type) {
      case PlatformEventType.volumeUp:
        if (settings.autoscrollSpeedVolumeKeys) {
          final prevPhase = _autoscrollController.phase;
          if (_autoscrollController.onVolumeUp()) {
            _showAutoscrollActionHud(prevPhase);
          }
        }
      case PlatformEventType.volumeDown:
        if (settings.autoscrollSpeedVolumeKeys) {
          final prevPhase = _autoscrollController.phase;
          if (_autoscrollController.onVolumeDown()) {
            _showAutoscrollActionHud(prevPhase);
          }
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
            _broadcastPresenterScroll();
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
          _scrollManuallyByLines(6);
        }
      case MediaButtonBehaviour.scrollDownNextSong:
        if (_canvasController.canScrollDown) {
          _scrollManuallyByLines(6);
        } else {
          _openNextPlaylistSong();
        }
    }
  }

  void _syncEyeFocusToCanvas() {
    _canvasController.setEyeFocusLines(_autoscrollController.eyeFocusLines);
  }

  void _onCanvasChanged() {
    final y = _canvasController.scrollY;
    if (_autoscrollController.isRunning ||
        (y - _lastObservedCanvasScrollY).abs() > 0.5) {
      _lastObservedCanvasScrollY = y;
      _broadcastPresenterScroll();
    }
  }

  void _broadcastPresenterScroll() {
    if (!mounted || _canvasController.lineHeightPx <= 0) return;
    final cast = ref.read(castControllerProvider);
    if (!cast.isPresenter) return;
    final maxStartLines = math.max(0.0, _canvasController.totalLines - 1);
    final startLines =
        (_canvasController.scrollY / _canvasController.lineHeightPx)
            .clamp(0.0, maxStartLines);
    final slideCount = slideLineCountForMode(cast.scrollMode);
    String? visibleText;
    double endLines;
    if (slideCount > 0) {
      endLines = startLines + slideCount;
      final arranged = _lastPipelineResult?.arranged;
      if (arranged != null && arranged.lines.isNotEmpty) {
        final startIdx = _canvasController.focusedSlideStartLineIndex(
          arranged.lines.length,
        );
        final endIdx = (startIdx + slideCount).clamp(0, arranged.lines.length);
        final slice = <String>[];
        for (var i = startIdx; i < endIdx; i++) {
          slice.add(formatArrangedLineForCastSlide(arranged.lines[i]));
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
    final gen = ++_loadGeneration;
    final targetRef = _songRef;
    await _libraryController.initialized;
    if (!mounted || gen != _loadGeneration) return;
    final tweak = await _userDataStore.getTweak(targetRef);
    if (!mounted || gen != _loadGeneration) return;

    final library = ref.read(libraryControllerProvider);
    final settings = library.settings;
    var appliedCustomSpeed = false;
    var restoredTransposition = false;
    var restoredCapo = false;
    int? nextTransposition;
    int? nextCapo;
    double? nextCustomSpeed;
    if (tweak != null) {
      if (!_userEditedTransposition &&
          settings.restoreTransposition &&
          tweak.transposition != 0) {
        nextTransposition = tweak.transposition.remainder(12);
        restoredTransposition = true;
      }
      if (!_userEditedCapo &&
          settings.restoreTransposition &&
          tweak.capo != null) {
        nextCapo = tweak.capo!.clamp(0, 12);
        restoredCapo = true;
      }
      if (!_userEditedSpeed && tweak.autoscrollSpeed != null) {
        _autoscrollController.setSpeed(
          tweak.autoscrollSpeed!,
          notifyPersistence: false,
        );
        nextCustomSpeed = tweak.autoscrollSpeed;
        appliedCustomSpeed = true;
      }
    }
    if (restoredTransposition || restoredCapo || appliedCustomSpeed) {
      final s = AppStrings.of(context);
      final parts = <String>[
        if (restoredTransposition && nextTransposition != null)
          nextTransposition > 0 ? '+$nextTransposition' : '$nextTransposition',
        if (restoredCapo && nextCapo != null)
          nextCapo > 0
              ? s.t('Capo $nextCapo', 'Kapo $nextCapo')
              : s.t('Capo Off', 'Bez kapo'),
        if (appliedCustomSpeed && nextCustomSpeed != null)
          '${nextCustomSpeed.toStringAsFixed(2)} /s',
      ];
      final summary = s.t(
        'Preferences: ${parts.join(' · ')}',
        'Preferencje: ${parts.join(' · ')}',
      );
      _appliedPrefsTimer?.cancel();
      setState(() {
        if (nextTransposition != null) _transposition = nextTransposition;
        if (nextCapo != null) _userCapo = nextCapo;
        if (nextCustomSpeed != null) _savedCustomSpeed = nextCustomSpeed;
        _appliedPrefsBanner = summary;
      });
      _appliedPrefsTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _appliedPrefsBanner = null);
      });
    }
    if (!_userEditedSpeed && !appliedCustomSpeed) {
      final item = library.resolveRef(targetRef);
      final metaSpeed =
          item?.publicSong?.defaultVersion?.scrollSpeed ??
          item?.customSong?.scrollSpeed;
      if (metaSpeed != null && metaSpeed > 0.01 && metaSpeed <= 2.0) {
        _autoscrollController.setSpeed(metaSpeed, notifyPersistence: false);
      }
    }

    if (restoredTransposition) {
      final cast = ref.read(castControllerProvider);
      if (cast.isPresenter) {
        unawaited(
          ref
              .read(castControllerProvider.notifier)
              .broadcastTransposition(_transposition),
        );
      }
    }

    if (settings.autoscrollAutostart &&
        !widget.isCastLive &&
        !_autostartTriggered) {
      _autostartTriggered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || gen != _loadGeneration) return;
        _autoscrollController.start();
        if (_autoscrollController.isRunning) {
          final s = AppStrings.of(context);
          _showHudMessage(
            s.t('Autoscroll started', 'Autoprzewijanie uruchomione'),
          );
        }
      });
    }
  }

  void _handleAutoscrollSpeedChanged(double speed) {
    _userEditedSpeed = true;
    final settings = ref.read(libraryControllerProvider).settings;
    if (settings.autoscrollIndividualSpeed && mounted) {
      setState(() => _savedCustomSpeed = speed);
    }
    _speedSaver.schedule((ref: _songRef, speed: speed));
  }

  Future<void> _persistSongTweak({
    SongRef? songRef,
    int? transposition,
    int? capo,
    bool clearCapo = false,
    double? autoscrollSpeed,
    bool clearAutoscrollSpeed = false,
  }) {
    final targetRef = songRef ?? _songRef;
    final next = _tweakWriteQueue.then((_) async {
      final existing = await _userDataStore.getTweak(targetRef);
      final resolvedCapo = clearCapo ? null : (capo ?? existing?.capo);
      final normalizedCapo = resolvedCapo?.clamp(0, 12);
      await _userDataStore.upsertTweak(
        SongTweak(
          songRef: targetRef,
          transposition: transposition ?? existing?.transposition ?? 0,
          capo: normalizedCapo,
          autoscrollSpeed: clearAutoscrollSpeed
              ? null
              : (autoscrollSpeed ?? existing?.autoscrollSpeed),
        ),
      );
      await _libraryController.recordTweakUpdated(targetRef);
    });
    _tweakWriteQueue = next.catchError((Object _) {});
    return next;
  }

  SongTweak? _currentSongTweak() {
    if (widget.isCastLive || widget.isEphemeral) return null;
    final tweak = SongTweak(
      songRef: _songRef,
      transposition: _transposition,
      capo: _userCapo,
      autoscrollSpeed: _savedCustomSpeed,
    );
    return tweak.isDefault ? null : tweak;
  }

  void _applyCapo(int next, {int? officialCapo, bool showHud = true}) {
    _userEditedCapo = true;
    _appliedPrefsTimer?.cancel();
    final clamped = next.clamp(0, 12);
    final defaultCapo =
        (officialCapo != null && officialCapo > 0) ? officialCapo : 0;
    final matchesDefault = clamped == defaultCapo;
    setState(() {
      _userCapo = matchesDefault ? null : clamped;
      _appliedPrefsBanner = null;
    });
    if (clamped > 0) {
      unawaited(
        _libraryController.recordRatingMilestone(
          RatingMilestones.transposeOrAutoscroll,
        ),
      );
    }
    if (showHud) {
      final s = AppStrings.of(context);
      _showHudMessage(
        clamped > 0
            ? s.t('Capo: Fret $clamped', 'Kapodaster: próg $clamped')
            : s.t('Capo: Off', 'Kapodaster: brak'),
      );
    }
    final settings = ref.read(libraryControllerProvider).settings;
    if (!widget.isCastLive &&
        !widget.isEphemeral &&
        settings.restoreTransposition) {
      unawaited(
        _persistSongTweak(
          capo: matchesDefault ? null : clamped,
          clearCapo: matchesDefault,
        ),
      );
    }
  }

  void _resetSongPreferences() {
    _appliedPrefsTimer?.cancel();
    _userEditedTransposition = true;
    _userEditedCapo = true;
    _userEditedSpeed = true;
    final defaultSpeed = ref
        .read(libraryControllerProvider)
        .settings
        .autoscrollSpeed;
    _autoscrollController.setSpeed(defaultSpeed, notifyPersistence: false);
    setState(() {
      _transposition = 0;
      _userCapo = null;
      _savedCustomSpeed = null;
      _appliedPrefsBanner = null;
    });
    if (!widget.isCastLive && !widget.isEphemeral) {
      final targetRef = _songRef;
      final next = _tweakWriteQueue.then((_) async {
        await _userDataStore.deleteTweak(targetRef);
        await _libraryController.recordTweakUpdated(targetRef);
      });
      _tweakWriteQueue = next.catchError((Object _) {});
      unawaited(next);
    }
    final cast = ref.read(castControllerProvider);
    if (cast.isPresenter) {
      unawaited(
        ref.read(castControllerProvider.notifier).broadcastTransposition(0),
      );
    }
    if (mounted) {
      final s = AppStrings.of(context);
      _showHudMessage(
        s.t('Song preferences reset', 'Zresetowano preferencje piosenki'),
      );
    }
  }

  void _applyTransposition(int next, {bool showHud = true}) {
    _userEditedTransposition = true;
    _appliedPrefsTimer?.cancel();
    final normalized = next.remainder(12);
    setState(() {
      _transposition = normalized;
      _appliedPrefsBanner = null;
    });
    if (normalized != 0) {
      unawaited(
        _libraryController.recordRatingMilestone(
          RatingMilestones.transposeOrAutoscroll,
        ),
      );
    }
    if (showHud) {
      final s = AppStrings.of(context);
      final label = normalized == 0
          ? '0'
          : (normalized > 0 ? '+$normalized' : '$normalized');
      _showHudMessage(s.t('Transpose: $label', 'Transpozycja: $label'));
    }
    final settings = ref.read(libraryControllerProvider).settings;
    if (!widget.isCastLive &&
        !widget.isEphemeral &&
        settings.restoreTransposition) {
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

  bool get _hasDismissibleDockedPanel =>
      _activePanel == _DockedPanel.transpose ||
      _activePanel == _DockedPanel.autoscroll;

  void _togglePanel(_DockedPanel panel) {
    setState(() {
      _activePanel = _activePanel == panel ? _DockedPanel.none : panel;
    });
  }

  Future<void> _confirmDeleteCustomSong(CustomSong song) async {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t('Delete song?', 'Usunąć piosenkę?')),
        content: Text(
          s.t(
            'Remove "${song.title}" from My Songs?',
            'Usunąć "${song.title}" z Moich piosenek?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.deleteLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref
        .read(libraryControllerProvider.notifier)
        .deleteCustomSong(song.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.t('Deleted "${song.title}"', 'Usunięto "${song.title}"'),
        ),
      ),
    );
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.customSongs);
    }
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
      case PreviewTopBarAction.managePlaylists:
        if (widget.isEphemeral) {
          final s = AppStrings.of(context);
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  s.t(
                    'Save a personal copy first to add this song to playlists.',
                    'Najpierw zapisz własną kopię, aby dodać piosenkę do playlisty.',
                  ),
                ),
              ),
            );
        } else {
          unawaited(showManagePlaylistsSheet(context, ref, item.ref));
        }
      case PreviewTopBarAction.randomSong:
        _openAnotherRandomSong(item.ref);
      case PreviewTopBarAction.cast:
        final cast = ref.read(castControllerProvider);
        if (cast.isInRoom) {
          _togglePanel(_DockedPanel.cast);
        } else {
          unawaited(context.push(AppRoutes.cast));
        }
      case PreviewTopBarAction.fullscreen:
        _setFullscreen(!_isFullscreen);
    }
  }

  void _openAnotherRandomSong(SongRef exclude, {bool showHud = false}) {
    final picked = ref
        .read(libraryControllerProvider.notifier)
        .pickRandomSongWithContext(
          exclude: exclude,
          playlistId: widget.playlistId,
        );
    if (picked == null) return;
    if (showHud && mounted) {
      final s = AppStrings.of(context);
      _showHudMessage(
        s.t(
          'Random song: ${picked.item.title}',
          'Losowa piosenka: ${picked.item.title}',
        ),
      );
    }
    _autoscrollController.stop();
    unawaited(_platformEventSub?.cancel());
    _platformEventSub = null;
    unawaited(
      ref.read(libraryControllerProvider.notifier).recordSongOpen(picked.item.ref),
    );
    context.pushReplacement(
      songPreviewPath(
        picked.item.ref,
        playlistId: picked.playlistId,
        playlistIndex: picked.playlistIndex,
      ),
    );
  }

  void _adjustAutoscrollFromArrowKey({required bool faster}) {
    final prevPhase = _autoscrollController.phase;
    if (faster) {
      switch (prevPhase) {
        case AutoscrollPhase.waiting:
          _autoscrollController.skipInitialPause();
        case AutoscrollPhase.scrolling:
        case AutoscrollPhase.ending:
          _autoscrollController.addSpeed(
            AutoscrollController.volumeBtnsSpeedStep,
          );
        case AutoscrollPhase.nextSongCountdown:
        case AutoscrollPhase.off:
          break;
      }
    } else {
      switch (prevPhase) {
        case AutoscrollPhase.waiting:
        case AutoscrollPhase.nextSongCountdown:
          _autoscrollController.stop();
        case AutoscrollPhase.scrolling:
        case AutoscrollPhase.ending:
          _autoscrollController.addSpeed(
            -AutoscrollController.volumeBtnsSpeedStep,
          );
        case AutoscrollPhase.off:
          break;
      }
    }
    _showAutoscrollActionHud(prevPhase);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    final isKeyDown = event is KeyDownEvent;
    final isKeyRepeat = event is KeyRepeatEvent;
    if (!isKeyDown && !isKeyRepeat) return KeyEventResult.ignored;
    final primary = FocusManager.instance.primaryFocus?.context;
    if (primary != null &&
        (primary.widget is EditableText ||
            primary.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.arrowDown) {
      if (_autoscrollController.isRunning) {
        _adjustAutoscrollFromArrowKey(faster: true);
      } else {
        _scrollManuallyByLines(3);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (_autoscrollController.isRunning) {
        _adjustAutoscrollFromArrowKey(faster: false);
      } else {
        _scrollManuallyByLines(-3);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      _scrollManuallyByLines(10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _scrollManuallyByLines(-10);
      return KeyEventResult.handled;
    }

    if (!isKeyDown) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.gameButtonA) {
      _toggleAutoscrollWithHud();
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
    if (key == LogicalKeyboardKey.arrowLeft &&
        (HardwareKeyboard.instance.isAltPressed ||
            (!_latestSettings.horizontalScroll &&
                _canvasController.maxScrollX <= 1.0))) {
      if (_resolvePlaylistStep(-1) != null) {
        _openPlaylistSongStep(-1);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowRight &&
        (HardwareKeyboard.instance.isAltPressed ||
            (!_latestSettings.horizontalScroll &&
                _canvasController.maxScrollX <= 1.0))) {
      if (_resolvePlaylistStep(1) != null) {
        _openPlaylistSongStep(1);
        return KeyEventResult.handled;
      }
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
      _setFullscreen(!_isFullscreen);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_isFullscreen) {
        _setFullscreen(false);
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
    if (_isFullscreen && !kIsWeb) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    _hudTimer?.cancel();
    _appliedPrefsTimer?.cancel();
    unawaited(_platformEventSub?.cancel());
    _platformEventSub = null;
    _releasePlatformHardware();
    _autoscrollController.removeListener(_syncEyeFocusToCanvas);
    _canvasController.removeListener(_onCanvasChanged);
    unawaited(_fontSizeSaver.dispose(flushPending: true));
    unawaited(_speedSaver.dispose(flushPending: true));
    _autoscrollController.dispose();
    _canvasController.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CastScrollControl>(
      castControllerProvider.select((s) => s.scrollMode),
      (prev, next) {
        if (prev != next && next != CastScrollControl.none) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _broadcastPresenterScroll();
          });
        }
      },
    );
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
      final currentCastSongId = castSong?.id;
      if (currentCastSongId != _lastCastSongId) {
        final hadPreviousSong = _lastCastSongId != null;
        _lastCastSongId = currentCastSongId;
        final nextTransposition =
            (cast.isSpectator &&
                cast.followTransposition &&
                cast.session?.songTransposition != null)
            ? cast.session!.songTransposition!.remainder(12)
            : 0;
        _lastAppliedCastScrollStart = -1;
        if (hadPreviousSong ||
            nextTransposition != _transposition ||
            _spectatorShowFullLyrics ||
            _autoscrollController.isRunning) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _autoscrollController.stop();
            _canvasController.resetScroll();
            if (_transposition != nextTransposition ||
                _spectatorShowFullLyrics ||
                _spectatorScrollPaused) {
              setState(() {
                _transposition = nextTransposition;
                _spectatorShowFullLyrics = false;
                _spectatorScrollPaused = false;
              });
            }
          });
        }
      }
      resolvedItem = castSong == null
          ? null
          : SongListItem.fromCustom(
              castSong.toCustomSong(newId: castSong.id),
            );
      // Spectator auto-follows presenter transposition & scroll when enabled.
      if (!cast.followScroll && _spectatorScrollPaused) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _spectatorScrollPaused) {
            setState(() => _spectatorScrollPaused = false);
          }
        });
      }
      if (cast.isSpectator &&
          cast.followTransposition &&
          cast.session?.songTransposition != null) {
        final target = cast.session!.songTransposition!.remainder(12);
        if (target != _transposition) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _transposition != target) {
              setState(() => _transposition = target);
            }
          });
        }
      }
      final remoteScroll = cast.session?.scroll;
      if (cast.isSpectator &&
          cast.followScroll &&
          !_spectatorScrollPaused &&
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
      resolvedItem = widget.isEphemeral
          ? SongListItem.fromCustom(widget.ephemeralSong!)
          : library.resolveRef(_songRef);
      if (resolvedItem != null &&
          cast.isPresenter &&
          !_presenterBroadcastedInitial) {
        _presenterBroadcastedInitial = true;
        final broadcastItem = resolvedItem;
        final contextPlaylist = widget.playlistId == null
            ? null
            : library.playlists
                  .where((p) => p.id == widget.playlistId)
                  .firstOrNull;
        final contextPlaylistIdx = contextPlaylist == null
            ? null
            : (widget.playlistIndex ??
                  contextPlaylist.songs.indexWhere(
                    (s) => s.storageKey == _songRef.storageKey,
                  ));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(
              ref
                  .read(castControllerProvider.notifier)
                  .presentSongItem(
                    broadcastItem,
                    transposition: _transposition,
                    playlist: contextPlaylist,
                    playlistIndex:
                        contextPlaylistIdx != null && contextPlaylistIdx >= 0
                        ? contextPlaylistIdx
                        : null,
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
    final int? officialKey =
        version?.key ?? item.publicSong?.key ?? item.customSong?.key;
    final int? officialCapo =
        version?.capo ?? item.publicSong?.capo ?? item.customSong?.capo;
    final int effectiveCapo = widget.isCastLive
        ? (officialCapo ?? 0)
        : (_userCapo ?? officialCapo ?? 0);
    final int? songCapo = effectiveCapo > 0 ? effectiveCapo : null;
    final strummingPattern =
        (strummingRaw != null && strummingRaw.trim().isNotEmpty)
        ? StrummingPattern.parse(
            strummingRaw,
            tempoBpm: tempoBpm,
            metre: metre,
          )
        : null;

    final savedPlaylistCount = widget.isEphemeral
        ? 0
        : (library.isFavourite(item.ref) ? 1 : 0) +
              library.playlists
                  .where(
                    (pl) => pl.songs.any(
                      (s) => s.storageKey == item.ref.storageKey,
                    ),
                  )
                  .length;
    final isAdmin = ref.watch(adminAuthProvider.select((a) => a.isSignedIn));
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final appBarBg = theme.appBarTheme.backgroundColor ?? songbookAppBarBlue;
    final canvasBg = theme.brightness == Brightness.dark
        ? (theme.scaffoldBackgroundColor == Colors.black
              ? Colors.black
              : const Color(0xFF141518))
        : theme.scaffoldBackgroundColor;
    final fullscreenTopInset = _isFullscreen
        ? MediaQuery.paddingOf(context).top
        : 0.0;

    final pinnedActions = settings.previewTopBarActions;
    final hasToolbar = settings.showPreviewToolbar && pinnedActions.isNotEmpty;
    final menuActions = hasToolbar
        ? PreviewTopBarAction.values
              .where((a) => !pinnedActions.contains(a))
              .toList(growable: false)
        : PreviewTopBarAction.values;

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
    final nextPlaylistTitle =
        (activePlaylist != null &&
            activePlaylistIdx >= 0 &&
            activePlaylistIdx + 1 < activePlaylist.songs.length)
        ? library.resolveRef(activePlaylist.songs[activePlaylistIdx + 1])?.title
        : null;

    final ephemeralPlaylist = widget.ephemeralPlaylist;
    final availableEphemeralIndices = ephemeralPlaylist == null
        ? const <int>[]
        : <int>[
            for (var i = 0; i < ephemeralPlaylist.entries.length; i++)
              if (!ephemeralPlaylist.entries[i].unavailable &&
                  ephemeralPlaylist.entries[i].song != null)
                i,
          ];
    final currentEphemeralAvailPos =
        (ephemeralPlaylist != null &&
            widget.ephemeralPlaylistIndex != null &&
            availableEphemeralIndices.isNotEmpty)
        ? availableEphemeralIndices.indexOf(widget.ephemeralPlaylistIndex!)
        : -1;
    final prevEphemeralIndex = currentEphemeralAvailPos > 0
        ? availableEphemeralIndices[currentEphemeralAvailPos - 1]
        : null;
    final nextEphemeralIndex =
        (currentEphemeralAvailPos >= 0 &&
            currentEphemeralAvailPos + 1 < availableEphemeralIndices.length)
        ? availableEphemeralIndices[currentEphemeralAvailPos + 1]
        : null;
    final nextEphemeralTitle = nextEphemeralIndex != null
        ? ephemeralPlaylist?.entries[nextEphemeralIndex].song?.title
        : null;

    final castPlaylist = cast.isInRoom ? cast.session?.playlist : null;
    final useCastPlaylistBar =
        castPlaylist != null &&
        castPlaylist.songs.isNotEmpty &&
        (widget.isCastLive ||
            (activePlaylist == null &&
                ephemeralPlaylist == null &&
                cast.isPresenter &&
                cast.session?.song?.id == item.ref.songId));
    final useLocalPlaylistBar =
        !useCastPlaylistBar &&
        activePlaylist != null &&
        activePlaylist.songs.length > 1 &&
        activePlaylistIdx >= 0;
    final useEphemeralPlaylistBar =
        !useCastPlaylistBar &&
        !useLocalPlaylistBar &&
        ephemeralPlaylist != null &&
        availableEphemeralIndices.length > 1 &&
        currentEphemeralAvailPos >= 0;
    final showBottomPlaylistBar =
        !_isFullscreen &&
        (useCastPlaylistBar || useLocalPlaylistBar || useEphemeralPlaylistBar);
    final castNextSongTitle =
        (castPlaylist != null &&
            castPlaylist.currentIndex >= 0 &&
            castPlaylist.currentIndex + 1 < castPlaylist.songs.length)
        ? castPlaylist.songs[castPlaylist.currentIndex + 1].title
        : null;

    final presenterSlideLines = cast.isPresenter
        ? slideLineCountForMode(cast.scrollMode)
        : 0;
    final remoteScroll = cast.session?.scroll;
    final isSpectatorSlideMode =
        widget.isCastLive &&
        cast.isSpectator &&
        cast.followScroll &&
        remoteScroll != null &&
        slideLineCountForMode(remoteScroll.mode) > 0;
    final spectatorSlideText = isSpectatorSlideMode
        ? (remoteScroll.visibleText ?? '').trim()
        : null;
    final showSpectatorSlides =
        isSpectatorSlideMode && !_spectatorShowFullLyrics;
    final effectiveDisplayStyle =
        (widget.isCastLive && cast.isSpectator && !cast.showChords)
        ? ChordsDisplayStyle.lyricsOnly
        : settings.chordsDisplayStyle;

    void openSongInfo() {
      unawaited(
        showSongDetailsDialog(
          context,
          item,
          activeVersion: version,
          detectedKey: _detectedKeyLabel,
          isOfficialKey: _isOfficialKey,
          userPreferences: _currentSongTweak(),
          isEphemeral: widget.isEphemeral,
        ),
      );
    }

    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: _isFullscreen ? canvasBg : null,
        drawer: const SongbookDrawer(),
        drawerEnableOpenDragGesture: false,
        body: Stack(
          children: [
            Column(
              children: [
                if (_isFullscreen && fullscreenTopInset > 0)
                  ColoredBox(
                    key: const ValueKey<String>('fullscreen_notch_top_margin'),
                    color: canvasBg,
                    child: SizedBox(
                      height: fullscreenTopInset,
                      width: double.infinity,
                    ),
                  ),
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
                            // Row 1: Hamburger + Back + multi-line Title & Artist + More options.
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
                                      if (widget.onBackOverride != null) {
                                        widget.onBackOverride!();
                                      } else if (Navigator.of(context).canPop()) {
                                        Navigator.of(context).pop();
                                      } else {
                                        context.go(AppRoutes.top);
                                      }
                                    },
                                  ),
                                  const SizedBox(width: 2),
                                  Expanded(
                                    child: Tooltip(
                                      message: s.t(
                                        'Song info',
                                        'Informacje o piosence',
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: openSongInfo,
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
                                                    color: Colors.white
                                                        .withValues(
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
                                    ),
                                  ),
                                  if (songCapo != null && songCapo > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 6),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => _togglePanel(
                                          _DockedPanel.transpose,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(
                                              alpha: 0.18,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: Text(
                                            s.t(
                                              'Capo $songCapo',
                                              'Kapo $songCapo',
                                            ),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              height: 1.15,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  PopupMenuButton<String>(
                                    icon: const Icon(
                                      Icons.more_vert,
                                      color: Colors.white,
                                    ),
                                    padding: const EdgeInsets.all(10),
                                    tooltip: s.t(
                                      'More options',
                                      'Więcej opcji',
                                    ),
                                    onSelected: (choice) {
                                      if (choice == 'info') {
                                        openSongInfo();
                                      } else if (choice == 'toggle_toolbar') {
                                        unawaited(
                                          _libraryController.updateSettings(
                                            settings.copyWith(
                                              showPreviewToolbar:
                                                  !settings.showPreviewToolbar,
                                            ),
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
                                          !widget.isCastLive &&
                                          !widget.isEphemeral &&
                                          item.customSong != null) {
                                        unawaited(
                                          context.push(
                                            '${AppRoutes.editor}/${Uri.encodeComponent(item.customSong!.id)}',
                                          ),
                                        );
                                      } else if (choice == 'propose' &&
                                          !widget.isCastLive &&
                                          !widget.isEphemeral &&
                                          item.customSong != null) {
                                        unawaited(
                                          showProposeSongDialog(
                                            context,
                                            ref,
                                            item.customSong!,
                                          ),
                                        );
                                      } else if (choice == 'delete' &&
                                          !widget.isCastLive &&
                                          !widget.isEphemeral &&
                                          item.customSong != null) {
                                        unawaited(
                                          _confirmDeleteCustomSong(
                                            item.customSong!,
                                          ),
                                        );
                                      } else if (choice == 'admin_edit' &&
                                          item.publicSong != null) {
                                        unawaited(
                                          openAdminOfficialSongEditor(
                                            context,
                                            song: item.publicSong!,
                                            onDeleted: () {
                                              if (mounted && context.canPop()) {
                                                context.pop();
                                              }
                                            },
                                          ),
                                        );
                                      } else if (choice == 'copy' &&
                                          item.publicSong != null) {
                                        unawaited(
                                          savePersonalCopyAndNotify(
                                            context,
                                            ref,
                                            item.publicSong!,
                                          ),
                                        );
                                      } else if (choice == 'copy' &&
                                          widget.isEphemeral &&
                                          item.customSong != null) {
                                        unawaited(
                                          saveEphemeralCopyAndNotify(
                                            context,
                                            ref,
                                            item.customSong!,
                                          ),
                                        );
                                      } else {
                                        final parsed =
                                            PreviewTopBarAction.fromId(choice);
                                        if (parsed != null) {
                                          _triggerAction(parsed, item);
                                        }
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      for (final action in menuActions)
                                        PopupMenuItem<String>(
                                          value: action.id,
                                          child: ListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.zero,
                                            leading:
                                                action ==
                                                        PreviewTopBarAction
                                                            .cast &&
                                                    cast.isInRoom
                                                ? const Icon(
                                                    Icons.cast_connected,
                                                    color: Color(0xFFFFD54F),
                                                  )
                                                : _buildActionIcon(action),
                                            title: Text(
                                              previewActionLabel(action, s),
                                            ),
                                          ),
                                        ),
                                      if (menuActions.isNotEmpty)
                                        const PopupMenuDivider(),
                                      if (pinnedActions.isNotEmpty)
                                        PopupMenuItem<String>(
                                          value: 'toggle_toolbar',
                                          child: ListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.zero,
                                            leading: Icon(
                                              hasToolbar
                                                  ? Icons
                                                        .visibility_off_outlined
                                                  : Icons.visibility_outlined,
                                            ),
                                            title: Text(
                                              hasToolbar
                                                  ? s.t(
                                                      'Hide toolbar',
                                                      'Ukryj pasek narzędzi',
                                                    )
                                                  : s.t(
                                                      'Show toolbar',
                                                      'Pokaż pasek narzędzi',
                                                    ),
                                            ),
                                          ),
                                        ),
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
                                      if (!widget.isCastLive &&
                                          !widget.isEphemeral &&
                                          item.customSong != null) ...[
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
                                        PopupMenuItem<String>(
                                          value: 'propose',
                                          child: ListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.zero,
                                            leading: const Icon(
                                              Icons.publish_outlined,
                                            ),
                                            title: Text(
                                              item.customSong!.originalSongId !=
                                                      null
                                                  ? s.t(
                                                      'Propose improvement to catalog',
                                                      'Zaproponuj poprawkę do katalogu',
                                                    )
                                                  : s.t(
                                                      'Propose to catalog',
                                                      'Zaproponuj do katalogu',
                                                    ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (item.publicSong != null && isAdmin)
                                        PopupMenuItem<String>(
                                          value: 'admin_edit',
                                          child: ListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.zero,
                                            leading: const Icon(
                                              Icons.admin_panel_settings_outlined,
                                            ),
                                            title: Text(
                                              s.t(
                                                '[Admin] Edit official song',
                                                '[Admin] Edytuj oficjalną piosenkę',
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (item.publicSong != null ||
                                          (widget.isEphemeral &&
                                              item.customSong != null))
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
                                      if (!widget.isCastLive &&
                                          !widget.isEphemeral &&
                                          item.customSong != null)
                                        PopupMenuItem<String>(
                                          value: 'delete',
                                          child: ListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.zero,
                                            leading: Icon(
                                              Icons.delete_outline,
                                              color: colorScheme.error,
                                            ),
                                            title: Text(
                                              s.t(
                                                'Delete song',
                                                'Usuń piosenkę',
                                              ),
                                              style: TextStyle(
                                                color: colorScheme.error,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (hasToolbar) ...[
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                              // Row 2: Full-width toolbar below title and artist.
                              SizedBox(
                                height: 40,
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final fitsEvenly =
                                        pinnedActions.length * 44 <=
                                        constraints.maxWidth;
                                    if (fitsEvenly) {
                                      return Row(
                                        children: [
                                          for (final action in pinnedActions)
                                            Expanded(
                                              child: Center(
                                                child: _buildTopBarActionButton(
                                                  action,
                                                  item,
                                                  savedPlaylistCount,
                                                  cast.isInRoom,
                                                  appBarBg,
                                                ),
                                              ),
                                            ),
                                        ],
                                      );
                                    }
                                    return SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      child: Row(
                                        children: [
                                          for (final action in pinnedActions)
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 2,
                                                  ),
                                              child: _buildTopBarActionButton(
                                                action,
                                                item,
                                                savedPlaylistCount,
                                                cast.isInRoom,
                                                appBarBg,
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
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
                  child: Stack(
                    children: [
                      if (showSpectatorSlides)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _hasDismissibleDockedPanel
                              ? () => setState(
                                  () => _activePanel = _DockedPanel.none,
                                )
                              : null,
                          child: _SpectatorSlideView(
                            slideText: spectatorSlideText ?? '',
                            viewStart: remoteScroll.viewStart,
                            songKey: cast.session?.song?.id ?? '',
                            fontFamily: settings.fontFamily.fontFamily,
                            baseFontSize: _liveFontSize ?? settings.fontSize,
                            notation: settings.chordsNotation,
                            showChords: cast.showChords,
                          ),
                        )
                      else
                        LyricsCanvasWidget(
                          controller: _canvasController,
                          rawContent: rawContent,
                          separateTabs: version?.tabs,
                          sourceNotation: sourceNotation,
                          targetNotation: settings.chordsNotation,
                          displayStyle: effectiveDisplayStyle,
                          fontFamily: settings.fontFamily,
                          fontSize: _liveFontSize ?? settings.fontSize,
                          transposition: _transposition,
                          officialKey: officialKey,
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
                            _showHudMessage(
                              s.t(
                                'Font: ${nextSize.round()} pt',
                                'Czcionka: ${nextSize.round()} pt',
                              ),
                            );
                          },
                          onChordTap:
                              _hasDismissibleDockedPanel ||
                                  (!settings.playChordOnTap &&
                                      !settings.openChordDiagramOnTap)
                              ? null
                              : (chordName) {
                                  if (_autoscrollController.isRunning) {
                                    _autoscrollController.stop();
                                  }
                                  if (settings.playChordOnTap) {
                                    ref
                                        .read(chordAudioPlayerProvider)
                                        .playChordName(
                                          chordName,
                                          notation: settings.chordsNotation,
                                        );
                                  }
                                  if (settings.openChordDiagramOnTap) {
                                    _openChordsSheet(initialChord: chordName);
                                  }
                                },
                          onCanvasTap: () {
                            if (_hasDismissibleDockedPanel) {
                              setState(() => _activePanel = _DockedPanel.none);
                              return;
                            }
                            if (_autoscrollController.isRunning) {
                              _autoscrollController.stop();
                            }
                          },
                          onCanvasDoubleTap:
                              _hasDismissibleDockedPanel ||
                                  !settings.autoscrollDoubleTapStart
                              ? null
                              : () {
                                  if (!_autoscrollController.isRunning) {
                                    _toggleAutoscrollWithHud();
                                  }
                                },
                          onManualScrollLines: (delta) {
                            _autoscrollController.onManualScroll(delta);
                            _broadcastPresenterScroll();
                            if (widget.isCastLive &&
                                cast.isSpectator &&
                                cast.followScroll &&
                                !_spectatorScrollPaused &&
                                delta.abs() > 0.15) {
                              setState(() => _spectatorScrollPaused = true);
                            }
                          },
                          onPipelineUpdated: (result) {
                            _lastPipelineResult = result;
                            final unique = result.uniqueChordNames.toList(
                              growable: false,
                            );
                            final key = detectDisplayKeyLabel(
                              result,
                              notation: settings.chordsNotation,
                              forceSharps: settings.forceSharpNotes,
                            );
                            if (!mounted) return;
                            if (_detectedKeyLabel != key ||
                                _isOfficialKey != result.isOfficialKey ||
                                !listEquals(_uniqueChords, unique)) {
                              setState(() {
                                _uniqueChords = unique;
                                _detectedKeyLabel = key;
                                _isOfficialKey = result.isOfficialKey;
                              });
                            }
                            if (cast.isPresenter &&
                                slideLineCountForMode(cast.scrollMode) > 0) {
                              _broadcastPresenterScroll();
                            }
                          },
                        ),
                      if (!widget.isCastLive &&
                          cast.isSpectator &&
                          cast.session?.song != null)
                        Positioned(
                          right: 12,
                          bottom: _hudMessage != null ? 56 : 14,
                          child: ActionChip(
                            key: const ValueKey<String>('cast_sync_back_chip'),
                            avatar: const Icon(
                              Icons.cast_connected,
                              size: 16,
                            ),
                            label: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 220),
                              child: Text(
                                s.t(
                                  'Sync: ${cast.session!.song!.title}',
                                  'Wróć: ${cast.session!.song!.title}',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            onPressed: () => unawaited(
                              context.push('${AppRoutes.song}/cast/live'),
                            ),
                          ),
                        ),
                      if (!showSpectatorSlides &&
                          widget.isCastLive &&
                          cast.isSpectator &&
                          cast.followScroll &&
                          _spectatorScrollPaused)
                        Positioned(
                          right: 12,
                          bottom: _hudMessage != null ? 56 : 14,
                          child: ActionChip(
                            avatar: const Icon(Icons.sync, size: 16),
                            label: Text(
                              s.t(
                                'Sync to presenter',
                                'Synchronizuj z prowadzącym',
                              ),
                            ),
                            onPressed: () {
                              setState(() => _spectatorScrollPaused = false);
                              final scroll = ref
                                  .read(castControllerProvider)
                                  .session
                                  ?.scroll;
                              if (scroll != null &&
                                  _canvasController.lineHeightPx > 0) {
                                _lastAppliedCastScrollStart = scroll.viewStart;
                                final targetPx =
                                    scroll.viewStart *
                                    _canvasController.lineHeightPx;
                                _canvasController.scrollByPixels(
                                  dy: targetPx - _canvasController.scrollY,
                                );
                              }
                            },
                          ),
                        ),
                      if (_appliedPrefsBanner != null && !_isFullscreen)
                        Positioned(
                          top: 10,
                          left: 16,
                          right: 16,
                          child: Center(
                            child: Material(
                              color: colorScheme.secondaryContainer.withValues(
                                alpha: 0.95,
                              ),
                              borderRadius: BorderRadius.circular(20),
                              elevation: 3,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  4,
                                  4,
                                  4,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.display_settings_outlined,
                                      size: 15,
                                      color: colorScheme.onSecondaryContainer,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        _appliedPrefsBanner!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              color: colorScheme
                                                  .onSecondaryContainer,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        minimumSize: const Size(0, 28),
                                      ),
                                      onPressed: _resetSongPreferences,
                                      child: Text(
                                        s.t('Reset', 'Resetuj'),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: s.t('Dismiss', 'Zamknij'),
                                      visualDensity: VisualDensity.compact,
                                      constraints: const BoxConstraints(
                                        minWidth: 28,
                                        minHeight: 28,
                                      ),
                                      padding: EdgeInsets.zero,
                                      icon: Icon(
                                        Icons.close,
                                        size: 16,
                                        color:
                                            colorScheme.onSecondaryContainer,
                                      ),
                                      onPressed: () {
                                        _appliedPrefsTimer?.cancel();
                                        setState(
                                          () => _appliedPrefsBanner = null,
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_hudMessage != null)
                        Positioned(
                          left: 24,
                          right: 24,
                          bottom: 16,
                          child: IgnorePointer(
                            child: Center(
                              child: Material(
                                color: colorScheme.inverseSurface.withValues(
                                  alpha: 0.9,
                                ),
                                borderRadius: BorderRadius.circular(20),
                                elevation: 3,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    _hudMessage!,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: colorScheme.onInverseSurface,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_activePanel != _DockedPanel.none)
                  MediaQuery.removePadding(
                    context: context,
                    removeBottom: showBottomPlaylistBar,
                    child: switch (_activePanel) {
                      _DockedPanel.transpose => TransposeDockedPanel(
                        transposition: _transposition,
                        detectedKeyLabel: _detectedKeyLabel,
                        isOfficialKey: _isOfficialKey,
                        capo: songCapo,
                        onCapoChanged: widget.isCastLive
                            ? null
                            : (c) => _applyCapo(
                                c,
                                officialCapo: officialCapo,
                                showHud: false,
                              ),
                        savePerSongEnabled: settings.restoreTransposition,
                        onToggleSavePerSong:
                            (widget.isCastLive || widget.isEphemeral)
                            ? null
                            : (enabled) {
                                unawaited(
                                  ref
                                      .read(libraryControllerProvider.notifier)
                                      .updateSettings(
                                        settings.copyWith(
                                          restoreTransposition: enabled,
                                        ),
                                      ),
                                );
                                if (enabled) {
                                  unawaited(
                                    _persistSongTweak(
                                      transposition: _transposition,
                                      capo: _userCapo,
                                      clearCapo: _userCapo == null,
                                    ),
                                  );
                                }
                              },
                        onTransposeDelta: (d) => _applyTransposition(
                          _transposition + d,
                          showHud: false,
                        ),
                        onReset: () => _applyTransposition(0, showHud: false),
                        onClose: () =>
                            setState(() => _activePanel = _DockedPanel.none),
                      ),
                      _DockedPanel.autoscroll => AutoscrollDockedPanel(
                        controller: _autoscrollController,
                        individualSpeedEnabled:
                            settings.autoscrollIndividualSpeed,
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
                          if (enabled &&
                              !widget.isCastLive &&
                              !widget.isEphemeral) {
                            unawaited(
                              _persistSongTweak(
                                autoscrollSpeed: _autoscrollController.speed,
                              ),
                            );
                          }
                        },
                        onClose: () =>
                            setState(() => _activePanel = _DockedPanel.none),
                      ),
                      _DockedPanel.cast => CastDockedPanel(
                        onClose: () =>
                            setState(() => _activePanel = _DockedPanel.none),
                        onOpenHub: () =>
                            unawaited(context.push(AppRoutes.cast)),
                        isViewingLiveCastSong: widget.isCastLive,
                        canToggleSpectatorSlideView: isSpectatorSlideMode,
                        spectatorShowingSlides: showSpectatorSlides,
                        onToggleSpectatorSlideView: () => setState(
                          () => _spectatorShowFullLyrics =
                              !_spectatorShowFullLyrics,
                        ),
                        onSyncToLiveSong: () => unawaited(
                          context.push('${AppRoutes.song}/cast/live'),
                        ),
                      ),
                      _DockedPanel.none => const SizedBox.shrink(),
                    },
                  ),
                if (_activePanel != _DockedPanel.none && showBottomPlaylistBar)
                  const Divider(height: 1),
                if (useCastPlaylistBar && !_isFullscreen)
                  _PlaylistNavBar(
                    key: const ValueKey<String>('cast_playlist_nav_bar'),
                    playlistName: castPlaylist.name,
                    currentIndex: castPlaylist.currentIndex,
                    totalCount: castPlaylist.songs.length,
                    nextSongTitle: castNextSongTitle,
                    onOpenSetlist: () =>
                        unawaited(showCastQueueSheet(context, ref)),
                    onPrevious: cast.isPresenter && castPlaylist.hasPrevious
                        ? () => unawaited(_stepCastPlaylistTrack(-1))
                        : null,
                    onNext: cast.isPresenter && castPlaylist.hasNext
                        ? () => unawaited(_stepCastPlaylistTrack(1))
                        : null,
                  )
                else if (useLocalPlaylistBar && !_isFullscreen)
                  _PlaylistNavBar(
                    playlistName: activePlaylist.name,
                    currentIndex: activePlaylistIdx,
                    totalCount: activePlaylist.songs.length,
                    nextSongTitle: nextPlaylistTitle,
                    onOpenSetlist: () => unawaited(
                      _showPlaylistSetlistSheet(
                        activePlaylist,
                        activePlaylistIdx,
                        library,
                      ),
                    ),
                    onPrevious: activePlaylistIdx > 0
                        ? () => _openPlaylistSongStep(-1)
                        : null,
                    onNext: activePlaylistIdx < activePlaylist.songs.length - 1
                        ? () => _openPlaylistSongStep(1)
                        : null,
                  )
                else if (useEphemeralPlaylistBar && !_isFullscreen)
                  _PlaylistNavBar(
                    playlistName: ephemeralPlaylist.name,
                    currentIndex: currentEphemeralAvailPos,
                    totalCount: availableEphemeralIndices.length,
                    nextSongTitle: nextEphemeralTitle,
                    onOpenSetlist: () => unawaited(
                      _showEphemeralSetlistSheet(
                        ephemeralPlaylist,
                        availableEphemeralIndices,
                        widget.ephemeralPlaylistIndex ?? -1,
                      ),
                    ),
                    onPrevious: prevEphemeralIndex != null &&
                            widget.onSelectEphemeralIndex != null
                        ? () =>
                              widget.onSelectEphemeralIndex!(prevEphemeralIndex)
                        : null,
                    onNext: nextEphemeralIndex != null &&
                            widget.onSelectEphemeralIndex != null
                        ? () =>
                              widget.onSelectEphemeralIndex!(nextEphemeralIndex)
                        : null,
                  ),
              ],
            ),
            if (_isFullscreen)
              Positioned(
                right: 12,
                bottom: 12,
                child: SafeArea(
                  top: false,
                  child: IconButton.filledTonal(
                    tooltip: s.t(
                      'Exit fullscreen',
                      'Wyjdź z pełnego ekranu',
                    ),
                    icon: const Icon(Icons.fullscreen_exit),
                    onPressed: () => _setFullscreen(false),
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
    int savedPlaylistCount,
    bool isCastActive,
    Color appBarBg,
  ) {
    final s = AppStrings.of(context);
    final selectedBg = Colors.white.withValues(alpha: 0.22);
    const activeAccent = Color(0xFFFFD54F);

    if (action == PreviewTopBarAction.cast) {
      final isOpen = _activePanel == _DockedPanel.cast;
      return IconButton(
        key: const ValueKey<String>('preview_cast_action_btn'),
        tooltip: previewActionLabel(action, s),
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          foregroundColor: isCastActive ? activeAccent : Colors.white,
          backgroundColor: isOpen ? selectedBg : null,
        ),
        isSelected: isOpen,
        icon: Badge(
          isLabelVisible: isCastActive,
          backgroundColor: activeAccent,
          smallSize: 8,
          child: Icon(
            isCastActive ? Icons.cast_connected : Icons.cast_outlined,
          ),
        ),
        onPressed: () => _triggerAction(action, item),
      );
    }

    if (action == PreviewTopBarAction.managePlaylists) {
      final tonedBadgeBg = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.24),
        appBarBg,
      );
      return IconButton(
        key: const ValueKey<String>('preview_playlists_action_btn'),
        tooltip: previewActionLabel(action, s),
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(foregroundColor: Colors.white),
        icon: Badge(
          key: const ValueKey<String>('preview_playlists_badge'),
          isLabelVisible: savedPlaylistCount > 0,
          backgroundColor: tonedBadgeBg,
          textColor: Colors.white,
          label: Text('$savedPlaylistCount'),
          child: const Icon(Icons.queue_music_outlined),
        ),
        onPressed: () => _triggerAction(action, item),
      );
    }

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
          child: const TransposeIcon(),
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
            icon: Badge(
              isLabelVisible: running,
              backgroundColor: activeAccent,
              smallSize: 8,
              child: const Icon(Icons.speed_outlined),
            ),
            onPressed: () => _triggerAction(action, item),
          );
        },
      );
    }

    return IconButton(
      tooltip: previewActionLabel(action, s),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(foregroundColor: Colors.white),
      icon: _buildActionIcon(action),
      onPressed: () => _triggerAction(action, item),
    );
  }

  Widget _buildActionIcon(PreviewTopBarAction action) {
    return switch (action) {
      PreviewTopBarAction.transpose => const TransposeIcon(),
      PreviewTopBarAction.autoscroll => const Icon(Icons.speed_outlined),
      PreviewTopBarAction.chordDiagrams => const Icon(Icons.grid_on),
      PreviewTopBarAction.quickSettings => const Icon(Icons.tune),
      PreviewTopBarAction.managePlaylists => const Icon(
        Icons.queue_music_outlined,
      ),
      PreviewTopBarAction.randomSong => const Icon(Icons.shuffle),
      PreviewTopBarAction.cast => const Icon(Icons.cast_outlined),
      PreviewTopBarAction.fullscreen => const Icon(Icons.fullscreen),
    };
  }
}

/// Serializes an arranged [LyricsLine] for SongCast Slide View (`visible_text`)
/// while preserving chord fragments inside `[...]` brackets so mixed lyrics and
/// chords highlight accurately on spectator devices, and keeping mid-word chords
/// attached (e.g. `dzieci mu[Gm7]szą spać`) so hiding chords never splits words.
String formatArrangedLineForCastSlide(LyricsLine line) {
  final frags = line.fragments
      .where(
        (f) => f.type != LyricsTextType.lineWrapper && f.text.trim().isNotEmpty,
      )
      .toList(growable: false);
  if (frags.isEmpty) return '';

  final buf = StringBuffer();
  for (var i = 0; i < frags.length; i++) {
    final f = frags[i];
    final prev = i > 0 ? frags[i - 1] : null;
    final next = i + 1 < frags.length ? frags[i + 1] : null;

    final isMidWordChord =
        f.type == LyricsTextType.chords &&
        prev != null &&
        prev.type == LyricsTextType.regularText &&
        next != null &&
        next.type == LyricsTextType.regularText &&
        !next.text.startsWith(' ');

    final prevWasMidWordChord =
        prev != null &&
        prev.type == LyricsTextType.chords &&
        i >= 2 &&
        frags[i - 2].type == LyricsTextType.regularText &&
        f.type == LyricsTextType.regularText &&
        !f.text.startsWith(' ');

    if (buf.isNotEmpty && !isMidWordChord && !prevWasMidWordChord) {
      buf.write(' ');
    }

    final text = f.text.trim();
    if (f.type == LyricsTextType.chords) {
      if (text.startsWith('[') && text.endsWith(']')) {
        buf.write(text);
      } else {
        buf.write('[$text]');
      }
    } else {
      buf.write(text);
    }
  }
  return buf.toString();
}

/// Builds styled [InlineSpan]s for SongCast spectator Slide View, highlighting
/// bracketed inline chords (`lyrics [Dm Gm Bb A]`), chord-only lines, and
/// legacy unbracketed trailing chord sequences (e.g. `lyrics, Dm Gm Bb A`).
/// When [showChords] is `false`, chord tokens and chord-only lines are omitted.
List<InlineSpan> buildSpectatorSlideSpans({
  required String slideText,
  required ChordsNotation notation,
  required TextStyle normalStyle,
  required TextStyle chordStyle,
  bool showChords = true,
}) {
  if (slideText.isEmpty) return const [];

  final primaryParser = ChordParser(notation);
  final englishParser = notation == ChordsNotation.english
      ? null
      : ChordParser(ChordsNotation.english);
  final bracketChordPattern = RegExp(r'\[([^\[\]]+)\]');
  final decorationPattern = RegExp(r'^[|/\\()xX0-9.,:-]+$');
  final tokenPattern = RegExp(r'\S+');

  bool isRecognizedChordToken(String rawToken) {
    final cleaned = LyricsCanvasWidget.sanitizeTappedChordToken(rawToken);
    if (cleaned.isEmpty) return false;
    if (primaryParser.parseGeneralChord(cleaned) != null) return true;
    if (englishParser != null &&
        englishParser.parseGeneralChord(cleaned) != null) {
      return true;
    }
    return false;
  }

  final lines = slideText.split('\n');
  final renderedLines = <List<InlineSpan>>[];

  for (final line in lines) {
    // 1. Inline bracketed chords like `[Am]Hello [G]world` or `lyrics [Dm Gm Bb A]`
    if (bracketChordPattern.hasMatch(line)) {
      if (!showChords) {
        final lyricsOnly = line
            .replaceAll(bracketChordPattern, '')
            .replaceAll(RegExp(r' {2,}'), ' ')
            .trim();
        if (lyricsOnly.isNotEmpty) {
          renderedLines.add([TextSpan(text: lyricsOnly, style: normalStyle)]);
        }
        continue;
      }
      final lineSpans = <InlineSpan>[];
      var cursor = 0;
      for (final match in bracketChordPattern.allMatches(line)) {
        if (match.start > cursor) {
          lineSpans.add(
            TextSpan(
              text: line.substring(cursor, match.start),
              style: normalStyle,
            ),
          );
        }
        lineSpans.add(TextSpan(text: match.group(1)!, style: chordStyle));
        cursor = match.end;
      }
      if (cursor < line.length) {
        lineSpans.add(
          TextSpan(text: line.substring(cursor), style: normalStyle),
        );
      }
      renderedLines.add(lineSpans);
      continue;
    }

    // 2. Chord-only line (e.g. from Chords Above / Chords Only / legacy clients)
    final tokenMatches = tokenPattern.allMatches(line).toList();
    if (tokenMatches.isNotEmpty) {
      var chordTokens = 0;
      var nonDecorationTokens = 0;
      for (final m in tokenMatches) {
        final token = m.group(0)!;
        if (decorationPattern.hasMatch(token)) {
          continue;
        }
        nonDecorationTokens++;
        if (isRecognizedChordToken(token)) {
          chordTokens++;
        }
      }
      if (nonDecorationTokens > 0 && chordTokens == nonDecorationTokens) {
        if (showChords) {
          renderedLines.add([TextSpan(text: line, style: chordStyle)]);
        }
        continue;
      }

      // 3. Fallback for legacy unbracketed mixed lines with a trailing chord run
      // (e.g. `Na szlak moich blizn poprowadź palec, Dm Gm Bb A`).
      var trailStartIdx = tokenMatches.length;
      var trailChordCount = 0;
      var trailHasMultiCharChord = false;
      for (var k = tokenMatches.length - 1; k >= 0; k--) {
        final token = tokenMatches[k].group(0)!;
        if (decorationPattern.hasMatch(token)) {
          trailStartIdx = k;
          continue;
        }
        if (isRecognizedChordToken(token)) {
          trailChordCount++;
          final cleaned = LyricsCanvasWidget.sanitizeTappedChordToken(token);
          if (cleaned.length >= 2) {
            trailHasMultiCharChord = true;
          }
          trailStartIdx = k;
        } else {
          break;
        }
      }
      while (trailStartIdx < tokenMatches.length &&
          decorationPattern.hasMatch(tokenMatches[trailStartIdx].group(0)!)) {
        trailStartIdx++;
      }
      if (trailStartIdx > 0 &&
          trailStartIdx < tokenMatches.length &&
          trailChordCount >= 2 &&
          trailHasMultiCharChord) {
        final splitOffset = tokenMatches[trailStartIdx].start;
        if (!showChords) {
          final lyricsPrefix = line.substring(0, splitOffset).trimRight();
          if (lyricsPrefix.isNotEmpty) {
            renderedLines.add([
              TextSpan(text: lyricsPrefix, style: normalStyle),
            ]);
          }
        } else {
          renderedLines.add([
            TextSpan(text: line.substring(0, splitOffset), style: normalStyle),
            TextSpan(text: line.substring(splitOffset), style: chordStyle),
          ]);
        }
        continue;
      }
    }

    // 4. Plain lyric line
    renderedLines.add([TextSpan(text: line, style: normalStyle)]);
  }

  final spans = <InlineSpan>[];
  for (var i = 0; i < renderedLines.length; i++) {
    if (i > 0) spans.add(const TextSpan(text: '\n'));
    spans.addAll(renderedLines[i]);
  }
  return spans;
}

/// Computes the vertical translation (`dy` in logical px) and `opacity` for a
/// SongCast spectator slide transition.
///
/// - `direction > 0` (forward / scrolling down to next lines):
///   - incoming lines emerge from below (`+travelPx -> 0`) and fade in
///   - outgoing lines glide up (`0 -> -travelPx`) and fade out
/// - `direction < 0` (backward / scrolling up to previous lines):
///   - incoming lines emerge from above (`-travelPx -> 0`) and fade in
///   - outgoing lines glide down (`0 -> +travelPx`) and fade out
/// - `direction == 0` (neutral, e.g. toggling chords or switching songs):
///   - pure cross-fade (`dy == 0`)
({double dy, double opacity}) computeSpectatorSlideTransition({
  required int direction,
  required bool isIncoming,
  required double progress,
  required double travelPx,
}) {
  final p = progress.clamp(0.0, 1.0);
  if (direction == 0) {
    return (dy: 0.0, opacity: p);
  }
  final sign = direction > 0 ? 1.0 : -1.0;
  final dy = isIncoming
      ? sign * (1.0 - p) * travelPx
      : -sign * (1.0 - p) * travelPx;
  return (dy: dy, opacity: p);
}

class _SpectatorSlideView extends StatefulWidget {
  const _SpectatorSlideView({
    required this.slideText,
    required this.viewStart,
    required this.songKey,
    required this.fontFamily,
    required this.baseFontSize,
    required this.notation,
    required this.showChords,
  });

  final String slideText;
  final double viewStart;
  final String songKey;
  final String fontFamily;
  final double baseFontSize;
  final ChordsNotation notation;
  final bool showChords;

  @override
  State<_SpectatorSlideView> createState() => _SpectatorSlideViewState();
}

class _SpectatorSlideViewState extends State<_SpectatorSlideView> {
  int _direction = 0;
  int _transitionSeq = 0;

  @override
  void didUpdateWidget(covariant _SpectatorSlideView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.songKey != oldWidget.songKey) {
      _direction = 0;
      _transitionSeq++;
    } else if (widget.slideText != oldWidget.slideText) {
      final delta = widget.viewStart - oldWidget.viewStart;
      if (delta > 0.05) {
        _direction = 1;
      } else if (delta < -0.05) {
        _direction = -1;
      } else {
        _direction = 0;
      }
      _transitionSeq++;
    } else if (widget.showChords != oldWidget.showChords) {
      _direction = 0;
      _transitionSeq++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final chordColor = isDark
        ? const Color(0xFFFF6B6B)
        : const Color(0xFFD32F2F);
    final slideSize = (widget.baseFontSize * 1.35).clamp(22.0, 44.0);
    final travelPx = (slideSize * 1.35).clamp(32.0, 60.0);
    final normalStyle = TextStyle(
      fontFamily: widget.fontFamily,
      fontSize: slideSize,
      height: 1.45,
      fontWeight: FontWeight.w500,
      color: colorScheme.onSurface,
    );
    final chordStyle = normalStyle.copyWith(
      fontWeight: FontWeight.bold,
      color: chordColor,
    );

    final currentKey = ValueKey<String>(
      '$_transitionSeq|${widget.slideText}|${widget.showChords}',
    );
    final activeDirection = _direction;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          reverseDuration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          transitionBuilder: (child, animation) {
            final isIncoming = child.key == currentKey;
            return AnimatedBuilder(
              animation: animation,
              child: child,
              builder: (context, builtChild) {
                final step = computeSpectatorSlideTransition(
                  direction: activeDirection,
                  isIncoming: isIncoming,
                  progress: animation.value,
                  travelPx: travelPx,
                );
                return Opacity(
                  opacity: step.opacity,
                  child: Transform.translate(
                    offset: Offset(0, step.dy),
                    child: builtChild,
                  ),
                );
              },
            );
          },
          child: Text.rich(
            TextSpan(
              children: buildSpectatorSlideSpans(
                slideText: widget.slideText,
                notation: widget.notation,
                normalStyle: normalStyle,
                chordStyle: chordStyle,
                showChords: widget.showChords,
              ),
            ),
            key: currentKey,
            textAlign: TextAlign.center,
          ),
        ),
      ),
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
    super.key,
    required this.playlistName,
    required this.currentIndex,
    required this.totalCount,
    this.nextSongTitle,
    this.onOpenSetlist,
    this.onPrevious,
    this.onNext,
  });

  final String playlistName;
  final int currentIndex;
  final int totalCount;
  final String? nextSongTitle;
  final VoidCallback? onOpenSetlist;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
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
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: onOpenSetlist,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                '$playlistName · ${currentIndex + 1} / $totalCount',
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onSurface,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (onOpenSetlist != null) ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.queue_music,
                                size: 15,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ],
                        ),
                        if (nextSongTitle != null && nextSongTitle!.isNotEmpty)
                          Text(
                            s.t(
                              'Next: $nextSongTitle',
                              'Następna: $nextSongTitle',
                            ),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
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
