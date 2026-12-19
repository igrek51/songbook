import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../../platform/chord_audio.dart';
import '../../platform/platform_bridge.dart';
import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';
import '../preview/chord_diagrams_screen.dart';
import '../preview/lyrics_canvas.dart';
import '../preview/preview_panels.dart';
import '../preview/strumming_bar.dart';
import 'legacy_share_codec.dart';
import 'qr_code_dialog.dart';
import 'share_service.dart';

/// Creates a 30-day unified share link for a song and shows a clean copy dialog.
Future<void> showShareSongDialog(
  BuildContext context,
  WidgetRef ref,
  SongListItem item,
) async {
  final s = AppStrings.of(context);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _CreateShareDialog(
      title: s.t('Share "${item.title}"', 'Udostępnij "${item.title}"'),
      createShare: () {
        final service = ref.read(shareServiceProvider);
        if (item.customSong != null) {
          return service.shareCustomSong(item.customSong!);
        }
        return service.sharePublicSong(item.publicSong!);
      },
    ),
  );
}

/// Creates a 30-day unified share link for a playlist and shows a clean copy dialog.
Future<void> showSharePlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final s = AppStrings.of(context);
  final library = ref.read(libraryControllerProvider);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _CreateShareDialog(
      title: s.t('Share "${playlist.name}"', 'Udostępnij "${playlist.name}"'),
      createShare: () => ref.read(shareServiceProvider).sharePlaylist(
            playlist,
            publicSongs: library.publicSongs,
            customSongs: library.customSongs,
          ),
    ),
  );
}

class _CreateShareDialog extends ConsumerStatefulWidget {
  const _CreateShareDialog({
    required this.title,
    required this.createShare,
  });

  final String title;
  final Future<ShareCreated> Function() createShare;

  @override
  ConsumerState<_CreateShareDialog> createState() => _CreateShareDialogState();
}

class _CreateShareDialogState extends ConsumerState<_CreateShareDialog> {
  ShareCreated? _created;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.createShare();
      if (!mounted) return;
      setState(() {
        _created = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final platformBridge = ref.watch(platformBridgeProvider);
    final supportsNativeShare = platformBridge.supportsNativeFilePicker;

    void copyAndClose() {
      final url = _created!.url;
      unawaited(Clipboard.setData(ClipboardData(text: url)));
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('Share link copied', 'Skopiowano link')),
        ),
      );
    }

    return AlertDialog(
      title: Text(widget.title),
      content: _loading
          ? const SizedBox(
              height: 72,
              child: Center(child: CircularProgressIndicator()),
            )
          : _error != null
              ? Text(
                  s.t(
                    'Could not create share link: $_error',
                    'Nie udało się utworzyć linku: $_error',
                  ),
                  style: TextStyle(color: colorScheme.error),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.t(
                        'Anyone with this link can open and save a copy. Links expire automatically after 30 days.',
                        'Każdy z tym linkiem może otworzyć i zapisać kopię. Linki wygasają automatycznie po 30 dniach.',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colorScheme.outlineVariant),
                      ),
                      child: SelectableText(
                        _created!.url,
                        style: const TextStyle(
                          fontFamily: 'RobotoMono',
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
      actions: [
        if (_error != null)
          TextButton(onPressed: _run, child: Text(s.retryLabel)),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.closeLabel),
        ),
        if (_created != null) ...[
          OutlinedButton.icon(
            onPressed: () => unawaited(
              showQrCodeDialog(
                context,
                title: widget.title,
                data: _created!.url,
                subtitle: s.t(
                  'Scan with a phone camera to open this shared link.',
                  'Zeskanuj aparatem telefonu, aby otworzyć ten link.',
                ),
              ),
            ),
            icon: const Icon(Icons.qr_code_2, size: 18),
            label: Text(s.t('QR code', 'Kod QR')),
          ),
          if (supportsNativeShare) ...[
            OutlinedButton.icon(
              onPressed: copyAndClose,
              icon: const Icon(Icons.copy, size: 18),
              label: Text(s.t('Copy link', 'Kopiuj link')),
            ),
            FilledButton.icon(
              onPressed: () async {
                final url = _created!.url;
                final shared = await platformBridge.shareText(
                  text: url,
                  subject: widget.title,
                );
                if (!shared) {
                  await Clipboard.setData(ClipboardData(text: url));
                }
                if (context.mounted) {
                  Navigator.of(context).pop();
                  if (!shared) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          s.t('Share link copied', 'Skopiowano link'),
                        ),
                      ),
                    );
                  }
                }
              },
              icon: const Icon(Icons.share, size: 18),
              label: Text(s.shareLabel),
            ),
          ] else
            FilledButton.icon(
              onPressed: copyAndClose,
              icon: const Icon(Icons.copy, size: 18),
              label: Text(s.t('Copy link', 'Kopiuj link')),
            ),
        ],
      ],
    );
  }
}

enum _ShareError { missingCode, invalidOrExpired, networkError }

String _polishSongsCount(int count) {
  final mod100 = count % 100;
  final mod10 = count % 10;
  if (count == 1) return '1 piosenka';
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$count piosenki';
  }
  return '$count piosenek';
}

/// Full-screen preview for an incoming `/s/:shortId` share OR legacy `/song?d=`
/// link, with expiry banner and one-tap Save to My Songs / Save Playlist.
class SharedResourceScreen extends ConsumerStatefulWidget {
  const SharedResourceScreen({
    super.key,
    this.shortId,
    this.legacyEncodedData,
  });

  final String? shortId;
  final String? legacyEncodedData;

  @override
  ConsumerState<SharedResourceScreen> createState() =>
      _SharedResourceScreenState();
}

class _SharedResourceScreenState extends ConsumerState<SharedResourceScreen> {
  static const _uuid = Uuid();
  final LyricsCanvasController _canvasController = LyricsCanvasController();

  bool _loading = true;
  _ShareError? _error;
  ShareResolution? _resolution;
  int? _previewingPlaylistIndex;
  bool _savingSong = false;
  bool _savingPlaylist = false;
  bool _playlistSaved = false;
  final Set<String> _savedSongKeys = <String>{};
  int _transposition = 0;
  bool _showTransposeBar = false;
  double? _localFontSize;
  List<String> _uniqueChords = const [];
  String? _detectedKeyLabel;

  String _songSaveKey(SharedSongData song) =>
      '${song.shortId ?? ''}|${song.catalogSongId ?? ''}|${song.title}|${song.artistDisplay}';

  void _selectPlaylistEntry(int? index) {
    _canvasController.resetScroll();
    setState(() {
      _previewingPlaylistIndex = index;
      _transposition = 0;
      _uniqueChords = const [];
      _detectedKeyLabel = null;
    });
  }

  List<int> _availablePlaylistIndices(ResolvedSharedPlaylist playlist) {
    return [
      for (var i = 0; i < playlist.entries.length; i++)
        if (!playlist.entries[i].unavailable &&
            playlist.entries[i].song != null)
          i,
    ];
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant SharedResourceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shortId != oldWidget.shortId ||
        widget.legacyEncodedData != oldWidget.legacyEncodedData) {
      _canvasController.resetScroll();
      _previewingPlaylistIndex = null;
      _transposition = 0;
      _showTransposeBar = false;
      _localFontSize = null;
      _uniqueChords = const [];
      _detectedKeyLabel = null;
      _playlistSaved = false;
      _savedSongKeys.clear();
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (widget.legacyEncodedData != null &&
          widget.legacyEncodedData!.trim().isNotEmpty) {
        final legacy = LegacyShareCodec.decode(widget.legacyEncodedData!);
        if (!mounted) return;
        setState(() {
          _resolution = ShareResolution(
            type: 'song',
            song: SharedSongData(
              title: legacy.title,
              artistDisplay: legacy.artist ?? '',
              content: legacy.content,
              chordsNotation: legacy.chordsNotation,
            ),
          );
          _loading = false;
        });
        return;
      }

      if (widget.shortId == null || widget.shortId!.trim().isEmpty) {
        setState(() {
          _error = _ShareError.missingCode;
          _loading = false;
        });
        return;
      }

      final resolved = await ref
          .read(shareServiceProvider)
          .resolveShare(widget.shortId!.trim());
      if (!mounted) return;
      setState(() {
        _resolution = resolved;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      final isMissing = e.statusCode == 404 || e.statusCode == 410;
      setState(() {
        _error = isMissing
            ? _ShareError.invalidOrExpired
            : _ShareError.networkError;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = _ShareError.invalidOrExpired;
        _loading = false;
      });
    }
  }

  Future<void> _saveSharedSong(SharedSongData song) async {
    final key = _songSaveKey(song);
    if (_savingSong || _savedSongKeys.contains(key)) return;
    final s = AppStrings.of(context);
    setState(() => _savingSong = true);
    try {
      final custom = song.toCustomSong(id: _uuid.v4().replaceAll('-', ''));
      await ref
          .read(libraryControllerProvider.notifier)
          .saveCustomSong(custom, recordHistorySnapshot: false);
      if (!mounted) return;
      setState(() {
        _savedSongKeys.add(key);
        _savingSong = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Saved "${song.title}" to My Songs',
              'Zapisano "${song.title}" we Własnych',
            ),
          ),
          action: SnackBarAction(
            label: s.openLabel,
            onPressed: () {
              if (!mounted) return;
              unawaited(
                openSong(
                  context,
                  ref,
                  SongRef(songId: custom.id, isCustom: true),
                ),
              );
            },
          ),
        ),
      );
    } finally {
      if (mounted && _savingSong) {
        setState(() => _savingSong = false);
      }
    }
  }

  Future<void> _saveSharedPlaylist(ResolvedSharedPlaylist playlist) async {
    if (_savingPlaylist || _playlistSaved) return;
    final s = AppStrings.of(context);
    setState(() => _savingPlaylist = true);
    try {
      final notifier = ref.read(libraryControllerProvider.notifier);
      final refs = <SongRef>[];
      var savedCustomCount = 0;

      final newlySavedKeys = <String>{};
      for (final entry in playlist.entries) {
        if (entry.unavailable || entry.song == null) continue;
        if (entry.type == 'catalog' && entry.song!.catalogSongId != null) {
          refs.add(
            SongRef(songId: entry.song!.catalogSongId!, isCustom: false),
          );
        } else {
          final custom = entry.song!.toCustomSong(
            id: _uuid.v4().replaceAll('-', ''),
          );
          await notifier.saveCustomSong(custom, recordHistorySnapshot: false);
          refs.add(SongRef(songId: custom.id, isCustom: true));
          newlySavedKeys.add(_songSaveKey(entry.song!));
          savedCustomCount++;
        }
      }

      if (refs.isEmpty) {
        if (!mounted) return;
        setState(() => _savingPlaylist = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'No available songs to save in this playlist.',
                'Brak dostępnych piosenek do zapisania na tej playliście.',
              ),
            ),
          ),
        );
        return;
      }

      final created = await notifier.createPlaylist(playlist.name);
      await notifier.setPlaylistSongs(created.id, refs);

      if (!mounted) return;
      setState(() {
        _playlistSaved = true;
        _savingPlaylist = false;
        _savedSongKeys.addAll(newlySavedKeys);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Saved playlist "${playlist.name}" (${refs.length} songs'
                  '${savedCustomCount > 0 ? ', $savedCustomCount added to My Songs' : ''})',
              'Zapisano playlistę "${playlist.name}" (${_polishSongsCount(refs.length)}'
                  '${savedCustomCount > 0 ? ', $savedCustomCount dodano do Własnych' : ''})',
            ),
          ),
          action: SnackBarAction(
            label: s.openLabel,
            onPressed: () {
              if (!mounted) return;
              context.go(AppRoutes.playlists);
            },
          ),
        ),
      );
    } finally {
      if (mounted && _savingPlaylist) {
        setState(() => _savingPlaylist = false);
      }
    }
  }

  String _formatExpiry(AppStrings s, DateTime? expiresAt) {
    if (expiresAt == null) {
      return s.t('Shared by link', 'Udostępniono linkiem');
    }
    final local = expiresAt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final dateStr = '${local.year}-${two(local.month)}-${two(local.day)}';
    return s.t(
      'Shared by link · expires $dateStr',
      'Udostępniono linkiem · wygasa $dateStr',
    );
  }

  @override
  void dispose() {
    _canvasController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final settings = ref.watch(
      libraryControllerProvider.select((st) => st.settings),
    );
    final colorScheme = Theme.of(context).colorScheme;

    final homeLeading = context.canPop()
        ? null
        : IconButton(
            tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
            icon: const Icon(Icons.home_outlined),
            onPressed: () => context.go(AppRoutes.top),
          );

    if (_loading) {
      return Scaffold(
        appBar: AppBar(
          leading: homeLeading,
          title: Text(s.t('Shared Link', 'Udostępniony link')),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null || _resolution == null) {
      final errorText = switch (_error) {
        _ShareError.missingCode => s.t(
          'Missing share link code.',
          'Brak kodu linku udostępniania.',
        ),
        _ShareError.invalidOrExpired => s.t(
          'This share link is invalid or has expired.',
          'Ten link udostępniania jest nieprawidłowy lub wygasł.',
        ),
        _ShareError.networkError => s.t(
          'Could not reach server. Check your internet connection and try again.',
          'Nie można połączyć się z serwerem. Sprawdź połączenie z internetem i spróbuj ponownie.',
        ),
        null => s.t('Share unavailable', 'Udostępnienie niedostępne'),
      };
      return Scaffold(
        appBar: AppBar(
          leading: homeLeading,
          title: Text(s.t('Shared Link', 'Udostępniony link')),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link_off, size: 48, color: colorScheme.outline),
                const SizedBox(height: 12),
                Text(
                  errorText,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: _load,
                  child: Text(s.t('Try again', 'Spróbuj ponownie')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final sharedPlaylist = _resolution!.playlist;
    final previewingPlaylistSong =
        (sharedPlaylist != null &&
            _previewingPlaylistIndex != null &&
            _previewingPlaylistIndex! >= 0 &&
            _previewingPlaylistIndex! < sharedPlaylist.entries.length)
        ? sharedPlaylist.entries[_previewingPlaylistIndex!].song
        : null;
    final activeSong =
        previewingPlaylistSong ??
        (_resolution!.isSong ? _resolution!.song : null);

    if (activeSong != null) {
      final strumming =
          activeSong.strummingPattern != null &&
              activeSong.strummingPattern!.trim().isNotEmpty
          ? StrummingPattern.parse(
              activeSong.strummingPattern!,
              tempoBpm: activeSong.tempoBpm,
              metre: activeSong.metre,
            )
          : null;

      final availableIndices = sharedPlaylist != null
          ? _availablePlaylistIndices(sharedPlaylist)
          : const <int>[];
      final currentAvailPos =
          (_previewingPlaylistIndex != null && availableIndices.isNotEmpty)
          ? availableIndices.indexOf(_previewingPlaylistIndex!)
          : -1;
      final prevPlaylistIndex = currentAvailPos > 0
          ? availableIndices[currentAvailPos - 1]
          : null;
      final nextPlaylistIndex =
          (currentAvailPos >= 0 &&
              currentAvailPos + 1 < availableIndices.length)
          ? availableIndices[currentAvailPos + 1]
          : null;

      return Scaffold(
        appBar: AppBar(
          leading: previewingPlaylistSong != null
              ? IconButton(
                  tooltip: s.t('Back to playlist', 'Wróć do playlisty'),
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => _selectPlaylistEntry(null),
                )
              : homeLeading,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                activeSong.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (activeSong.artistDisplay.isNotEmpty)
                Text(
                  activeSong.artistDisplay,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: s.t('Transpose', 'Transpozycja'),
              isSelected: _showTransposeBar,
              icon: Badge(
                isLabelVisible: _transposition != 0,
                label: Text(
                  _transposition > 0 ? '+$_transposition' : '$_transposition',
                ),
                child: const TransposeIcon(),
              ),
              onPressed: () =>
                  setState(() => _showTransposeBar = !_showTransposeBar),
            ),
          ],
        ),
        body: Column(
          children: [
            Material(
              color: colorScheme.secondaryContainer.withValues(alpha: 0.45),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _formatExpiry(
                          s,
                          activeSong.expiresAt ?? sharedPlaylist?.expiresAt,
                        ),
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed:
                          (_savingSong ||
                              _savedSongKeys.contains(_songSaveKey(activeSong)))
                          ? null
                          : () => unawaited(_saveSharedSong(activeSong)),
                      icon: Icon(
                        _savedSongKeys.contains(_songSaveKey(activeSong))
                            ? Icons.check
                            : Icons.save_alt,
                        size: 18,
                      ),
                      label: Text(
                        _savedSongKeys.contains(_songSaveKey(activeSong))
                            ? s.t('Saved', 'Zapisano')
                            : s.t('Save to My Songs', 'Zapisz we Własnych'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (strumming != null && !strumming.isEmpty)
              StrummingBarWidget(pattern: strumming),
            Expanded(
              child: LyricsCanvasWidget(
                controller: _canvasController,
                rawContent: activeSong.content,
                separateTabs: activeSong.tabs,
                sourceNotation: activeSong.chordsNotation,
                targetNotation: settings.chordsNotation,
                displayStyle: settings.chordsDisplayStyle,
                fontFamily: settings.fontFamily,
                fontSize: _localFontSize ?? settings.fontSize,
                transposition: _transposition,
                forceSharps: settings.forceSharpNotes,
                horizontalScroll: settings.horizontalScroll,
                showEyeFocus: false,
                onFontSizeChanged: (next) =>
                    setState(() => _localFontSize = next.clamp(12.0, 48.0)),
                onChordTap:
                    (!settings.playChordOnTap &&
                        !settings.openChordDiagramOnTap)
                    ? null
                    : (chord) {
                        if (settings.playChordOnTap) {
                          ref
                              .read(chordAudioPlayerProvider)
                              .playChordName(
                                chord,
                                notation: settings.chordsNotation,
                              );
                        }
                        if (settings.openChordDiagramOnTap) {
                          unawaited(
                            showSongChordsSheet(
                              context,
                              ref,
                              uniqueChords: _uniqueChords,
                              initialChord: chord,
                            ),
                          );
                        }
                      },
                onHorizontalFling: (dir) {
                  if (dir > 0 && nextPlaylistIndex != null) {
                    _selectPlaylistEntry(nextPlaylistIndex);
                  } else if (dir < 0 && prevPlaylistIndex != null) {
                    _selectPlaylistEntry(prevPlaylistIndex);
                  }
                },
                onPipelineUpdated: (result) {
                  final unique = result.uniqueChordNames.toList(
                    growable: false,
                  );
                  final keyNote = settings.forceSharpNotes
                      ? convertToSharp(
                          result.detectedKey.baseMajorNote,
                          settings.chordsNotation,
                        )
                      : result.detectedKey.baseMajorNote;
                  final key = unique.isEmpty
                      ? null
                      : ChordNames.formatNoteName(
                          settings.chordsNotation,
                          keyNote,
                          minor: false,
                        );
                  if (!mounted) return;
                  if (unique.length != _uniqueChords.length ||
                      key != _detectedKeyLabel ||
                      !_listEquals(unique, _uniqueChords)) {
                    setState(() {
                      _uniqueChords = unique;
                      _detectedKeyLabel = key;
                    });
                  }
                },
              ),
            ),
            if (_showTransposeBar)
              TransposeDockedPanel(
                transposition: _transposition,
                detectedKeyLabel: _detectedKeyLabel,
                onTransposeDelta: (d) => setState(
                  () => _transposition = (_transposition + d).remainder(12),
                ),
                onReset: () => setState(() => _transposition = 0),
                onClose: () => setState(() => _showTransposeBar = false),
              )
            else if (previewingPlaylistSong != null &&
                sharedPlaylist != null &&
                availableIndices.length > 1 &&
                currentAvailPos >= 0)
              _SharedPlaylistNavBar(
                playlistName: sharedPlaylist.name,
                currentPosition: currentAvailPos,
                totalCount: availableIndices.length,
                onPrevious: prevPlaylistIndex != null
                    ? () => _selectPlaylistEntry(prevPlaylistIndex)
                    : null,
                onNext: nextPlaylistIndex != null
                    ? () => _selectPlaylistEntry(nextPlaylistIndex)
                    : null,
              ),
          ],
        ),
      );
    }

    // Shared Playlist view
    final playlist = _resolution!.playlist;
    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(
          leading: homeLeading,
          title: Text(s.t('Shared Link', 'Udostępniony link')),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link_off, size: 48, color: colorScheme.outline),
                const SizedBox(height: 12),
                Text(
                  s.t(
                    'This share link is invalid or unsupported.',
                    'Ten link udostępniania jest nieprawidłowy lub nieobsługiwany.',
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(leading: homeLeading, title: Text(playlist.name)),
      body: Column(
        children: [
          Material(
            color: colorScheme.secondaryContainer.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _formatExpiry(s, playlist.expiresAt),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: (_savingPlaylist || _playlistSaved)
                        ? null
                        : () => unawaited(_saveSharedPlaylist(playlist)),
                    icon: Icon(
                      _playlistSaved ? Icons.check : Icons.playlist_add,
                      size: 18,
                    ),
                    label: Text(
                      _playlistSaved
                          ? s.t('Saved', 'Zapisano')
                          : s.t('Save Playlist', 'Zapisz playlistę'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: playlist.entries.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final entry = playlist.entries[index];
                if (entry.unavailable || entry.song == null) {
                  return ListTile(
                    leading: const Icon(Icons.broken_image_outlined),
                    title: Text(
                      s.t('Unavailable song', 'Niedostępna piosenka'),
                    ),
                    subtitle: Text(
                      s.t(
                        'Expired or removed by owner',
                        'Wygasła lub została usunięta przez autora',
                      ),
                    ),
                  );
                }
                final song = entry.song!;
                final isSaved = _savedSongKeys.contains(_songSaveKey(song));
                return ListTile(
                  leading: Icon(
                    entry.type == 'catalog'
                        ? Icons.music_note_outlined
                        : Icons.edit_note,
                    color: colorScheme.primary,
                  ),
                  title: Text(song.title),
                  subtitle: song.artistDisplay.isNotEmpty
                      ? Text(song.artistDisplay)
                      : null,
                  trailing: IconButton(
                    tooltip: isSaved
                        ? s.t('Saved', 'Zapisano')
                        : s.t('Save to My Songs', 'Zapisz we Własnych'),
                    icon: Icon(
                      isSaved ? Icons.check : Icons.save_alt,
                      color: isSaved ? colorScheme.primary : null,
                    ),
                    onPressed: (_savingSong || isSaved)
                        ? null
                        : () => unawaited(_saveSharedSong(song)),
                  ),
                  onTap: () => _selectPlaylistEntry(index),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _SharedPlaylistNavBar extends StatelessWidget {
  const _SharedPlaylistNavBar({
    required this.playlistName,
    required this.currentPosition,
    required this.totalCount,
    this.onPrevious,
    this.onNext,
  });

  final String playlistName;
  final int currentPosition;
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
                  '$playlistName · ${currentPosition + 1} / $totalCount',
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
