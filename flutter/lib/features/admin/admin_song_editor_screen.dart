import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../../platform/chord_audio.dart';
import '../account/account_screens.dart';
import '../account/line_diff_view.dart';
import '../catalog/library_controller.dart';
import '../editor/lyrics_editor_toolbar.dart';
import '../editor/song_editor_screen.dart';
import '../preview/lyrics_canvas.dart';
import 'admin_artist_picker.dart';
import 'admin_service.dart';

/// Launches the full-screen Admin Official Song Editor (edit existing or create
/// new). Returns the saved [Song] when saved/reverted, or `null` if cancelled
/// or deleted (use [onDeleted] to react to deletion).
Future<Song?> openAdminOfficialSongEditor(
  BuildContext context, {
  Song? song,
  String? initialTitle,
  String? initialArtist,
  String? fulfillRequestId,
  VoidCallback? onDeleted,
}) async {
  final result = await Navigator.of(context).push<Object?>(
    MaterialPageRoute<Object?>(
      builder: (_) => AdminSongEditorScreen(
        song: song,
        initialTitle: initialTitle,
        initialArtist: initialArtist,
        fulfillRequestId: fulfillRequestId,
      ),
    ),
  );
  if (result == _kDeletedSentinel) {
    onDeleted?.call();
    return null;
  }
  return result is Song ? result : null;
}

const String _kDeletedSentinel = '__admin_song_deleted__';

/// Full-screen Admin Official Song Editor with live chord preview, chord helper
/// toolbar, AI Composer, smart multi-artist picker, official metadata editor,
/// pre-save diff confirmation with version mode toggle, and recorded update history.
class AdminSongEditorScreen extends ConsumerStatefulWidget {
  const AdminSongEditorScreen({
    super.key,
    this.song,
    this.initialTitle,
    this.initialArtist,
    this.fulfillRequestId,
  });

  final Song? song;
  final String? initialTitle;
  final String? initialArtist;
  final String? fulfillRequestId;

  @override
  ConsumerState<AdminSongEditorScreen> createState() =>
      _AdminSongEditorScreenState();
}

class _AdminSongEditorScreenState extends ConsumerState<AdminSongEditorScreen> {
  late Song? _currentSong;
  late String? _editingVersionId;
  late List<Artist> _selectedArtists;

  late final TextEditingController _titleCtrl;
  late final TextEditingController _langCtrl;
  late final TextEditingController _rankCtrl;
  late final TextEditingController _tempoCtrl;
  late final TextEditingController _metreCtrl;
  late final TextEditingController _strummingCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _commentCtrl;
  late final TextEditingController _tagsCtrl;
  late final TextEditingController _contentCtrl;
  final FocusNode _contentFocusNode = FocusNode();
  late final LyricsEditorSession _editorSession;
  final LyricsCanvasController _previewController = LyricsCanvasController();

  int? _key;
  int? _capo;
  ChordsNotation _notation = ChordsNotation.english;

  bool _metadataExpanded = false;
  int _mobilePane = 0; // 0 = Edit, 1 = Preview, 2 = Diff
  int _wideRightPane = 0; // 0 = Preview, 1 = Diff
  bool _saving = false;
  String? _initialArtistSearch;

  String _originalTitle = '';
  String _originalContent = '';
  String _originalLang = '';
  String _originalRank = '';
  String _originalTempo = '';
  String _originalMetre = '';
  String _originalStrumming = '';
  String _originalAuthor = '';
  String _originalComment = '';
  String _originalTags = '';
  int? _originalKey;
  int? _originalCapo;
  ChordsNotation _originalNotation = ChordsNotation.english;
  List<String> _originalArtistIds = const [];
  bool _isDirty = false;
  bool _suppressDirtyTracking = false;

  bool get _isNewSong => _currentSong == null;

  Iterable<TextEditingController> get _trackedControllers => [
    _titleCtrl,
    _langCtrl,
    _rankCtrl,
    _tempoCtrl,
    _metreCtrl,
    _strummingCtrl,
    _authorCtrl,
    _commentCtrl,
    _tagsCtrl,
    _contentCtrl,
  ];

  bool _computeIsDirty() {
    if (_titleCtrl.text != _originalTitle ||
        _contentCtrl.text != _originalContent ||
        _langCtrl.text != _originalLang ||
        _rankCtrl.text != _originalRank ||
        _tempoCtrl.text != _originalTempo ||
        _metreCtrl.text != _originalMetre ||
        _strummingCtrl.text != _originalStrumming ||
        _authorCtrl.text != _originalAuthor ||
        _commentCtrl.text != _originalComment ||
        _tagsCtrl.text != _originalTags ||
        _key != _originalKey ||
        _capo != _originalCapo ||
        _notation != _originalNotation) {
      return true;
    }
    if (_selectedArtists.length != _originalArtistIds.length) return true;
    for (var i = 0; i < _selectedArtists.length; i++) {
      if (_selectedArtists[i].id != _originalArtistIds[i]) return true;
    }
    return false;
  }

  void _syncDirtyState() {
    if (_suppressDirtyTracking) return;
    final next = _computeIsDirty();
    if (next != _isDirty && mounted) {
      setState(() => _isDirty = next);
    }
  }

  @override
  void initState() {
    super.initState();
    _currentSong = widget.song;
    _titleCtrl = TextEditingController();
    _langCtrl = TextEditingController();
    _rankCtrl = TextEditingController();
    _tempoCtrl = TextEditingController();
    _metreCtrl = TextEditingController();
    _strummingCtrl = TextEditingController();
    _authorCtrl = TextEditingController();
    _commentCtrl = TextEditingController();
    _tagsCtrl = TextEditingController();
    _contentCtrl = TextEditingController();
    _editorSession = LyricsEditorSession(
      textController: _contentCtrl,
      focusNode: _contentFocusNode,
      getNotation: () => _notation,
      getForceSharpNotes: () =>
          ref.read(libraryControllerProvider).settings.forceSharpNotes,
      getTrimWhitespaces: () =>
          ref.read(libraryControllerProvider).settings.trimWhitespaces,
      isMounted: () => mounted,
      onStateChanged: () {
        if (mounted) setState(() {});
      },
    );

    _loadFromSong(_currentSong);
    if (_isNewSong) {
      _metadataExpanded = true;
      _suppressDirtyTracking = true;
      try {
        if (widget.initialTitle != null &&
            widget.initialTitle!.trim().isNotEmpty) {
          _titleCtrl.text = widget.initialTitle!.trim();
          _originalTitle = _titleCtrl.text;
        }
        if (widget.initialArtist != null &&
            widget.initialArtist!.trim().isNotEmpty) {
          final allArtists = collectCatalogArtists(
            ref.read(libraryControllerProvider),
          );
          final match = matchProposalArtists(widget.initialArtist, allArtists);
          _selectedArtists = List<Artist>.of(match.matched);
          _originalArtistIds = _selectedArtists.map((a) => a.id).toList();
          if (match.unmatched.isNotEmpty) {
            _initialArtistSearch = match.unmatched.join(', ');
          }
        }
      } finally {
        _suppressDirtyTracking = false;
      }
    }
    for (final ctrl in _trackedControllers) {
      ctrl.addListener(_syncDirtyState);
    }
  }

  void _loadFromSong(Song? song, {String? versionId}) {
    _suppressDirtyTracking = true;
    try {
      _currentSong = song;
      final ver = song == null
          ? null
          : (versionId != null
                ? song.versions.where((v) => v.id == versionId).firstOrNull ??
                      song.defaultVersion
                : song.defaultVersion);
      _editingVersionId = ver?.id;
      _selectedArtists = song == null ? <Artist>[] : List<Artist>.of(song.artists);

      _titleCtrl.text = song?.title ?? '';
      _langCtrl.text = ver?.language ?? 'en';
      _rankCtrl.text = song?.rank?.toString() ?? '';
      _tempoCtrl.text = ver?.tempoBpm?.toString() ?? '';
      _metreCtrl.text = ver?.metre ?? '';
      _strummingCtrl.text = ver?.strummingPattern ?? '';
      _authorCtrl.text = song?.author ?? '';
      _commentCtrl.text = song?.comment ?? '';
      _tagsCtrl.text = song?.tags.join(', ') ?? '';
      _contentCtrl.text = ver?.content ?? '';

      _key = ver?.key ?? song?.key;
      _capo = ver?.capo ?? song?.capo;
      _notation = ver?.chordsNotation ?? ChordsNotation.english;

      _originalTitle = _titleCtrl.text;
      _originalContent = _contentCtrl.text;
      _originalLang = _langCtrl.text;
      _originalRank = _rankCtrl.text;
      _originalTempo = _tempoCtrl.text;
      _originalMetre = _metreCtrl.text;
      _originalStrumming = _strummingCtrl.text;
      _originalAuthor = _authorCtrl.text;
      _originalComment = _commentCtrl.text;
      _originalTags = _tagsCtrl.text;
      _originalKey = _key;
      _originalCapo = _capo;
      _originalNotation = _notation;
      _originalArtistIds = _selectedArtists.map((a) => a.id).toList();
      _isDirty = false;
      _editorSession.resetTracking();
    } finally {
      _suppressDirtyTracking = false;
    }
  }

  Future<void> _switchVersion(Song song, String versionId) async {
    if (_computeIsDirty()) {
      final s = AppStrings.of(context);
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            s.t('Discard unsaved changes?', 'Odrzucić niezapisane zmiany?'),
          ),
          content: Text(
            s.t(
              'Switching versions will discard your unsaved edits to this version.',
              'Zmiana wersji odrzuci niezapisane zmiany w tej wersji.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.t('Keep editing', 'Kontynuuj edycję')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.t('Discard', 'Odrzuć')),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() => _loadFromSong(song, versionId: versionId));
  }

  Future<void> _confirmLeaveScreen() async {
    final s = AppStrings.of(context);
    final action = await showDialog<_UnsavedExitAction>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('Unsaved changes', 'Niezapisane zmiany')),
        content: Text(
          s.t(
            'You have unsaved changes to this official song.',
            'Masz niezapisane zmiany w tej oficjalnej piosence.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedExitAction.cancel),
            child: Text(s.cancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedExitAction.discard),
            child: Text(s.t('Discard', 'Odrzuć')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedExitAction.save),
            child: Text(s.saveLabel),
          ),
        ],
      ),
    );
    if (!mounted || action == null || action == _UnsavedExitAction.cancel) {
      return;
    }
    if (action == _UnsavedExitAction.discard) {
      Navigator.of(context).pop();
      return;
    }
    await _confirmAndSave();
  }

  @override
  void dispose() {
    _editorSession.dispose();
    _titleCtrl.dispose();
    _langCtrl.dispose();
    _rankCtrl.dispose();
    _tempoCtrl.dispose();
    _metreCtrl.dispose();
    _strummingCtrl.dispose();
    _authorCtrl.dispose();
    _commentCtrl.dispose();
    _tagsCtrl.dispose();
    _contentCtrl.dispose();
    _contentFocusNode.dispose();
    _previewController.dispose();
    super.dispose();
  }

  Future<void> _openAiHelper() async {
    final forceSharps = ref
        .read(libraryControllerProvider)
        .settings
        .forceSharpNotes;
    await showAiChordHelperSheet(
      context,
      title: _titleCtrl.text,
      artist: _selectedArtists.map((a) => a.name).join(', '),
      currentLyrics: _contentCtrl.text,
      notation: _notation,
      forceSharps: forceSharps,
      onApplyFormatted: (
        formatted, {
        warning,
        showUndo = false,
        composedTitle,
        composedArtist,
      }) {
        if (composedTitle != null &&
            composedTitle.trim().isNotEmpty &&
            _titleCtrl.text.trim().isEmpty) {
          _titleCtrl.text = composedTitle.trim();
        }
        _editorSession.applyTextTransform((_) => formatted);
        if (!mounted) return;
        if (warning != null && warning.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(warning)),
          );
        }
      },
    );
  }

  List<String> _buildMetadataChangeSummary(AppStrings s) {
    final items = <String>[];
    if (_titleCtrl.text.trim() != _originalTitle.trim()) {
      items.add(s.t('Title: "${_titleCtrl.text.trim()}"', 'Tytuł: "${_titleCtrl.text.trim()}"'));
    }
    final nextArtistIds = _selectedArtists.map((a) => a.id).toList();
    if (nextArtistIds.join(',') != _originalArtistIds.join(',')) {
      final names = _selectedArtists.map((a) => a.name).join(', ');
      items.add(
        s.t(
          'Artists: ${names.isEmpty ? "(none)" : names}',
          'Artyści: ${names.isEmpty ? "(brak)" : names}',
        ),
      );
    }
    if (_langCtrl.text.trim().toLowerCase() != _originalLang.trim().toLowerCase()) {
      items.add(s.t('Lang: ${_langCtrl.text.trim()}', 'Język: ${_langCtrl.text.trim()}'));
    }
    if (_rankCtrl.text.trim() != _originalRank.trim()) {
      items.add(s.t('Rank: ${_rankCtrl.text.trim()}', 'Ranking: ${_rankCtrl.text.trim()}'));
    }
    if (_key != _originalKey) {
      items.add(s.t('Key changed', 'Zmieniono tonację'));
    }
    if (_capo != _originalCapo) {
      items.add(
        s.t(
          'Capo: ${_capo == null ? "None" : "Fret $_capo"}',
          'Kapodaster: ${_capo == null ? "Brak" : "Próg $_capo"}',
        ),
      );
    }
    return items;
  }

  Future<void> _confirmAndSave() async {
    final s = AppStrings.of(context);
    final trimmedTitle = _titleCtrl.text.trim();
    if (trimmedTitle.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t('Title cannot be empty.', 'Tytuł nie może być pusty.'),
          ),
        ),
      );
      setState(() => _metadataExpanded = true);
      return;
    }

    final rawRank = _rankCtrl.text.trim().replaceAll(',', '.');
    double? parsedRank;
    if (rawRank.isNotEmpty) {
      parsedRank = double.tryParse(rawRank);
      if (parsedRank == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Rank must be a valid number.',
                'Ranking musi być poprawną liczbą.',
              ),
            ),
          ),
        );
        setState(() => _metadataExpanded = true);
        return;
      }
    }

    final rawTempo = _tempoCtrl.text.trim();
    int? parsedTempo;
    if (rawTempo.isNotEmpty) {
      parsedTempo = int.tryParse(rawTempo);
      if (parsedTempo == null || parsedTempo <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t('Tempo must be a positive integer.', 'Tempo musi być dodatnią liczbą.'),
            ),
          ),
        );
        setState(() => _metadataExpanded = true);
        return;
      }
    }

    final activeVer = _currentSong?.versions
        .where((v) => v.id == _editingVersionId)
        .firstOrNull ??
        _currentSong?.defaultVersion;

    final confirm = await showDialog<_OfficialSaveDecision>(
      context: context,
      builder: (dialogCtx) => _ConfirmOfficialSongSaveDialog(
        isNewSong: _isNewSong,
        title: trimmedTitle,
        currentVersionNumber: activeVer?.versionNumber ?? 1,
        nextVersionNumber: _currentSong == null
            ? 1
            : (_currentSong!.versions
                      .map((v) => v.versionNumber)
                      .fold<int>(0, (a, b) => a > b ? a : b) +
                  1),
        oldContent: _originalContent,
        newContent: _contentCtrl.text,
        metadataChanges: _buildMetadataChangeSummary(s),
      ),
    );
    if (confirm == null || !mounted) return;

    setState(() => _saving = true);
    try {
      final songMeta = Map<String, Object?>.of(_currentSong?.metadata ?? const {});
      final author = _authorCtrl.text.trim();
      if (author.isNotEmpty) {
        songMeta['author'] = author;
      } else {
        songMeta.remove('author');
      }
      final comment = _commentCtrl.text.trim();
      if (comment.isNotEmpty) {
        songMeta['comment'] = comment;
      } else {
        songMeta.remove('comment');
      }
      final tags = _tagsCtrl.text
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      if (tags.isNotEmpty) {
        songMeta['tags'] = tags;
      } else {
        songMeta.remove('tags');
      }

      final verMeta = Map<String, Object?>.of(activeVer?.metadata ?? const {});
      verMeta['chords_notation'] = _notation.id;
      if (_key != null && _key! >= 0 && _key! <= 11) {
        verMeta['key'] = _key;
      } else {
        verMeta.remove('key');
      }
      if (_capo != null && _capo! >= 1 && _capo! <= 12) {
        verMeta['capo'] = _capo;
      } else {
        verMeta.remove('capo');
      }
      if (parsedTempo != null) {
        verMeta['tempo_bpm'] = parsedTempo;
      } else {
        verMeta.remove('tempo_bpm');
      }
      final metre = _metreCtrl.text.trim();
      if (metre.isNotEmpty) {
        verMeta['metre'] = metre;
      } else {
        verMeta.remove('metre');
      }
      final strumming = _strummingCtrl.text.trim();
      if (strumming.isNotEmpty) {
        verMeta['strumming_pattern'] = strumming;
      } else {
        verMeta.remove('strumming_pattern');
      }

      final lang = _langCtrl.text.trim().toLowerCase();
      final artistIds = _selectedArtists.map((a) => a.id).toList();
      final note = confirm.changeNote.trim().isEmpty
          ? null
          : confirm.changeNote.trim();

      final Song saved;
      if (_isNewSong) {
        saved = await ref
            .read(adminServiceProvider)
            .createSong(
              title: trimmedTitle,
              artistIds: artistIds,
              rank: parsedRank,
              metadata: songMeta,
              versions: [
                {
                  'version_number': 1,
                  'is_default': true,
                  if (lang.isNotEmpty) 'language': lang,
                  'content': _contentCtrl.text,
                  'metadata': verMeta,
                },
              ],
              changeNote: note,
              fulfillRequestId: widget.fulfillRequestId,
            );
      } else {
        final existingSong = _currentSong!;
        final List<Map<String, Object?>> versionsPayload;
        if (confirm.saveAsNewVersion) {
          final nextNum =
              existingSong.versions
                  .map((v) => v.versionNumber)
                  .fold<int>(0, (a, b) => a > b ? a : b) +
              1;
          versionsPayload = [
            for (final v in existingSong.versions)
              {
                'id': v.id,
                'version_number': v.versionNumber,
                'is_default': false,
                if (v.language != null) 'language': v.language,
                'content': v.content,
                'metadata': v.metadata,
              },
            {
              'version_number': nextNum,
              'is_default': true,
              if (lang.isNotEmpty) 'language': lang,
              'content': _contentCtrl.text,
              'metadata': verMeta,
            },
          ];
        } else {
          final targetId = activeVer?.id;
          versionsPayload = [
            if (existingSong.versions.isEmpty)
              {
                'version_number': 1,
                'is_default': true,
                if (lang.isNotEmpty) 'language': lang,
                'content': _contentCtrl.text,
                'metadata': verMeta,
              }
            else
              for (final v in existingSong.versions)
                if (v.id == targetId)
                  {
                    'id': v.id,
                    'version_number': v.versionNumber,
                    'is_default': v.isDefault,
                    if (lang.isNotEmpty) 'language': lang,
                    'content': _contentCtrl.text,
                    'metadata': verMeta,
                  }
                else
                  {
                    'id': v.id,
                    'version_number': v.versionNumber,
                    'is_default': v.isDefault,
                    if (v.language != null) 'language': v.language,
                    'content': v.content,
                    'metadata': v.metadata,
                  },
          ];
        }

        saved = await ref
            .read(adminServiceProvider)
            .updateSong(
              existingSong.id,
              title: trimmedTitle,
              artistIds: artistIds,
              rank: parsedRank,
              metadata: songMeta,
              versions: versionsPayload,
              changeNote: note,
            );
      }

      await ref
          .read(libraryControllerProvider.notifier)
          .applyOfficialSongUpsert(saved);
      unawaited(
        ref.read(libraryControllerProvider.notifier).syncCatalog(silent: true),
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isNewSong
                ? s.t(
                    'Published "${saved.title}" to official catalog',
                    'Opublikowano "${saved.title}" w oficjalnym katalogu',
                  )
                : s.t(
                    'Saved official update for "${saved.title}"',
                    'Zapisano oficjalną aktualizację dla "${saved.title}"',
                  ),
          ),
        ),
      );
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _openHistorySheet() async {
    final song = _currentSong;
    if (song == null) return;
    final revertedSong = await showModalBottomSheet<Song>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AdminSongHistorySheet(song: song),
    );
    if (revertedSong != null && mounted) {
      setState(() {
        _loadFromSong(revertedSong);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppStrings.of(context).t(
              'Reverted "${revertedSong.title}" to selected snapshot',
              'Przywrócono "${revertedSong.title}" do wybranej wersji',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _deleteSong() async {
    final song = _currentSong;
    if (song == null) return;
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          s.t('Delete official song?', 'Usunąć oficjalną piosenkę?'),
        ),
        content: Text(
          s.t(
            'Permanently remove "${song.title}" from the public catalog? Clients will delete it on next sync.',
            'Czy na pewno trwale usunąć "${song.title}" z publicznego katalogu? Aplikacje usuną ją przy kolejnej synchronizacji.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.deleteLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(adminServiceProvider).deleteSong(song.id);
      await ref
          .read(libraryControllerProvider.notifier)
          .applyOfficialSongDelete(song.id);
      unawaited(
        ref.read(libraryControllerProvider.notifier).syncCatalog(silent: true),
      );
      if (!mounted) return;
      Navigator.of(context).pop(_kDeletedSentinel);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final settings = ref.watch(
      libraryControllerProvider.select((st) => st.settings),
    );
    final colorScheme = Theme.of(context).colorScheme;
    final artistsLabel = _selectedArtists.isEmpty
        ? s.t('No artist', 'Brak artysty')
        : _selectedArtists.map((a) => a.name).join(', ');

    final metadataPanel = _buildMetadataPanel(context, s, settings);
    final toolbar = SongLyricsToolbar(
      session: _editorSession,
      onOpenAiHelper: _openAiHelper,
      enabled: !_saving,
    );

    Widget buildEditorPane() => Padding(
      padding: const EdgeInsets.all(10),
      child: TextField(
        key: const ValueKey<String>('admin_song_content_field'),
        controller: _contentCtrl,
        focusNode: _contentFocusNode,
        enabled: !_saving,
        expands: true,
        maxLines: null,
        minLines: null,
        textAlignVertical: TextAlignVertical.top,
        style: const TextStyle(
          fontFamily: 'RobotoMono',
          fontSize: 13.5,
          height: 1.45,
        ),
        decoration: InputDecoration(
          hintText: s.t(
            'Enter lyrics with chords in [brackets], e.g. Oh can\'t you [C]see...',
            'Wpisz tekst z chwytami w [nawiasach], np. Oh can\'t you [C]see...',
          ),
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.all(12),
        ),
        onChanged: (_) => _editorSession.handleTextFieldChanged(),
      ),
    );

    Widget buildPreviewPane() => LyricsCanvasWidget(
      controller: _previewController,
      rawContent: _contentCtrl.text,
      sourceNotation: _notation,
      targetNotation: settings.chordsNotation,
      displayStyle: settings.chordsDisplayStyle,
      fontFamily: settings.fontFamily,
      fontSize: settings.fontSize,
      transposition: 0,
      officialKey: _key,
      forceSharps: settings.forceSharpNotes,
      horizontalScroll: settings.horizontalScroll,
      showEyeFocus: false,
      onChordTap: settings.playChordOnTap
          ? (chord) => ref
                .read(chordAudioPlayerProvider)
                .playChordName(chord, notation: settings.chordsNotation)
          : null,
    );

    Widget buildDiffPane() => Padding(
      padding: const EdgeInsets.all(12),
      child: _isNewSong
          ? Center(
              child: Text(
                s.t(
                  'New official song (no previous version to diff against).',
                  'Nowa oficjalna piosenka (brak poprzedniej wersji do porównania).',
                ),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : LineDiffView(
              oldText: _originalContent,
              newText: _contentCtrl.text,
              maxHeight: 900,
            ),
    );

    return PopScope<Object?>(
      canPop: !_isDirty && !_saving,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _saving) return;
        unawaited(_confirmLeaveScreen());
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(
          _isNewSong
              ? s.t('New Official Song', 'Nowa oficjalna piosenka')
              : s.t('Edit Official Song', 'Edytuj oficjalną piosenkę'),
        ),
        actions: [
          if (!_isNewSong)
            IconButton(
              key: const ValueKey<String>('admin_song_history_btn'),
              tooltip: s.t('Update history', 'Historia aktualizacji'),
              icon: const Icon(Icons.history),
              onPressed: _saving ? null : () => unawaited(_openHistorySheet()),
            ),
          if (!_isNewSong)
            IconButton(
              tooltip: s.t('Delete official song', 'Usuń oficjalną piosenkę'),
              icon: const Icon(Icons.delete_outline),
              onPressed: _saving ? null : () => unawaited(_deleteSong()),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              key: const ValueKey<String>('admin_song_save_btn'),
              onPressed: _saving ? null : () => unawaited(_confirmAndSave()),
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_upload_outlined, size: 18),
              label: Text(s.saveLabel),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Compact summary header to toggle official metadata
          Material(
            color: colorScheme.surfaceContainerLow,
            child: InkWell(
              key: const ValueKey<String>('admin_metadata_toggle'),
              onTap: () =>
                  setState(() => _metadataExpanded = !_metadataExpanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.tune_outlined,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _titleCtrl.text.trim().isEmpty
                                ? s.t('Untitled song', 'Bez tytułu')
                                : _titleCtrl.text.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            '$artistsLabel · ${_langCtrl.text.trim().toUpperCase()}'
                            '${_capo != null ? ' · Capo $_capo' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(
                        () => _metadataExpanded = !_metadataExpanded,
                      ),
                      icon: Icon(
                        _metadataExpanded
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: 18,
                      ),
                      label: Text(
                        _metadataExpanded
                            ? s.t('Hide metadata', 'Ukryj metadane')
                            : s.t('Metadata', 'Metadane'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_metadataExpanded) metadataPanel,
          const Divider(height: 1),
          toolbar,
          const Divider(height: 1),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 840;
                if (isWide) {
                  return Row(
                    children: [
                      Expanded(child: buildEditorPane()),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                              child: Row(
                                children: [
                                  SegmentedButton<int>(
                                    segments: [
                                      ButtonSegment(
                                        value: 0,
                                        icon: const Icon(
                                          Icons.visibility_outlined,
                                          size: 16,
                                        ),
                                        label: Text(
                                          s.t('Live Preview', 'Podgląd'),
                                        ),
                                      ),
                                      ButtonSegment(
                                        value: 1,
                                        icon: const Icon(
                                          Icons.difference_outlined,
                                          size: 16,
                                        ),
                                        label: Text(s.t('Diff', 'Zmiany')),
                                      ),
                                    ],
                                    selected: {_wideRightPane},
                                    onSelectionChanged: (sel) => setState(
                                      () => _wideRightPane = sel.first,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: _wideRightPane == 0
                                  ? buildPreviewPane()
                                  : buildDiffPane(),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: SegmentedButton<int>(
                        segments: [
                          ButtonSegment(
                            value: 0,
                            label: Text(s.editLabel),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: Text(s.t('Preview', 'Podgląd')),
                          ),
                          ButtonSegment(
                            value: 2,
                            label: Text(s.t('Diff', 'Zmiany')),
                          ),
                        ],
                        selected: {_mobilePane},
                        onSelectionChanged: (sel) =>
                            setState(() => _mobilePane = sel.first),
                      ),
                    ),
                    Expanded(
                      child: switch (_mobilePane) {
                        0 => buildEditorPane(),
                        1 => buildPreviewPane(),
                        _ => buildDiffPane(),
                      },
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildMetadataPanel(
    BuildContext context,
    AppStrings s,
    AppSettings settings,
  ) {
    final song = _currentSong;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 330),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (song != null && song.versions.length > 1) ...[
              Wrap(
                spacing: 6,
                children: [
                  for (final v in song.versions)
                    ChoiceChip(
                      label: Text(
                        'v${v.versionNumber}${v.isDefault ? ' (${s.t('default', 'domyślna')})' : ''}',
                      ),
                      selected: v.id == _editingVersionId,
                      onSelected: (selected) {
                        if (!selected || v.id == _editingVersionId || _saving) {
                          return;
                        }
                        unawaited(_switchVersion(song, v.id));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              key: const ValueKey<String>('admin_song_title_field'),
              controller: _titleCtrl,
              enabled: !_saving,
              decoration: InputDecoration(
                labelText: s.t('Title', 'Tytuł'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            AdminArtistPicker(
              selectedArtists: _selectedArtists,
              initialSearchText: _initialArtistSearch,
              enabled: !_saving,
              onChanged: (next) => setState(() {
                _selectedArtists = next;
                _initialArtistSearch = null;
                _isDirty = _computeIsDirty();
              }),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _langCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: s.t('Language', 'Język'),
                      hintText: 'en / pl',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _rankCtrl,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: s.t('Rank', 'Ranking'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<ChordsNotation>(
                    initialValue: _notation,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: s.t('Notation', 'Notacja'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (final n in ChordsNotation.values)
                        DropdownMenuItem(
                          value: n,
                          child: Text(
                            n.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) {
                            if (v != null) {
                              setState(() {
                                _notation = v;
                                _isDirty = _computeIsDirty();
                                _editorSession.runValidation();
                              });
                            }
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int?>(
                    initialValue: _key,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: s.t('Key', 'Tonacja'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem<int?>(
                        value: null,
                        child: Text(s.t('Auto', 'Auto')),
                      ),
                      for (var i = 0; i < 12; i++)
                        DropdownMenuItem<int?>(
                          value: i,
                          child: Text(
                            ChordNames.formatMajorKeyPair(
                              settings.chordsNotation,
                              MajorKey.fromTonic(i),
                              forceSharps: settings.forceSharpNotes,
                            ),
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) => setState(() {
                            _key = v;
                            _isDirty = _computeIsDirty();
                          }),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<int?>(
                    initialValue: _capo,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: s.t('Capo', 'Kapodaster'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem<int?>(
                        value: null,
                        child: Text(s.t('None', 'Brak')),
                      ),
                      for (var fret = 1; fret <= 12; fret++)
                        DropdownMenuItem<int?>(
                          value: fret,
                          child: Text(s.t('Fret $fret', 'Próg $fret')),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) => setState(() {
                            _capo = v;
                            _isDirty = _computeIsDirty();
                          }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tempoCtrl,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: s.t('Tempo (BPM)', 'Tempo (BPM)'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _metreCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: s.t('Metre', 'Metrum'),
                      hintText: '4/4',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _strummingCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: s.t('Strumming', 'Bicie'),
                      hintText: 'D - DU - UDU',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _authorCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: s.t('Author / Composer', 'Autor'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _tagsCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: s.t('Tags (comma-separated)', 'Tagi (po przecinku)'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _commentCtrl,
              enabled: !_saving,
              decoration: InputDecoration(
                labelText: s.t('Comment / Notes', 'Komentarz'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _UnsavedExitAction { cancel, discard, save }

class _OfficialSaveDecision {
  const _OfficialSaveDecision({
    required this.saveAsNewVersion,
    required this.changeNote,
  });

  final bool saveAsNewVersion;
  final String changeNote;
}

class _ConfirmOfficialSongSaveDialog extends StatefulWidget {
  const _ConfirmOfficialSongSaveDialog({
    required this.isNewSong,
    required this.title,
    required this.currentVersionNumber,
    required this.nextVersionNumber,
    required this.oldContent,
    required this.newContent,
    required this.metadataChanges,
  });

  final bool isNewSong;
  final String title;
  final int currentVersionNumber;
  final int nextVersionNumber;
  final String oldContent;
  final String newContent;
  final List<String> metadataChanges;

  @override
  State<_ConfirmOfficialSongSaveDialog> createState() =>
      _ConfirmOfficialSongSaveDialogState();
}

class _ConfirmOfficialSongSaveDialogState
    extends State<_ConfirmOfficialSongSaveDialog> {
  final TextEditingController _noteCtrl = TextEditingController();
  bool _saveAsNewVersion = false;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final hasContentDiff = widget.oldContent != widget.newContent;
    return AlertDialog(
      title: Text(
        widget.isNewSong
            ? s.t('Publish Official Song', 'Opublikuj oficjalną piosenkę')
            : s.t('Review & Save Official Update', 'Zatwierdź oficjalną aktualizację'),
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.metadataChanges.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item in widget.metadataChanges)
                      Chip(
                        label: Text(item),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              if (!widget.isNewSong) ...[
                Text(
                  hasContentDiff
                      ? s.t('Lyrics & chords diff', 'Różnice w tekście i chwytach')
                      : s.t(
                          'No lyrics/chords content changes.',
                          'Brak zmian w treści tekstu i chwytów.',
                        ),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                if (hasContentDiff) ...[
                  const SizedBox(height: 6),
                  LineDiffView(
                    oldText: widget.oldContent,
                    newText: widget.newContent,
                    maxHeight: 210,
                  ),
                ],
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(
                        s.t(
                          'Update v${widget.currentVersionNumber} in-place',
                          'Nadpisz v${widget.currentVersionNumber}',
                        ),
                      ),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(
                        s.t(
                          'Save as v${widget.nextVersionNumber}',
                          'Zapisz jako v${widget.nextVersionNumber}',
                        ),
                      ),
                    ),
                  ],
                  selected: {_saveAsNewVersion},
                  onSelectionChanged: (sel) =>
                      setState(() => _saveAsNewVersion = sel.first),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const ValueKey<String>('admin_save_change_note_field'),
                controller: _noteCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: s.t(
                    'Change note (optional, recorded in update log)',
                    'Notatka zmiany (opcjonalnie, zapisana w historii)',
                  ),
                  hintText: s.t(
                    'e.g. Fixed chorus chords and added capo 2',
                    'np. Poprawiono chwyty w refrenie i dodano kapodaster 2',
                  ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        FilledButton.icon(
          key: const ValueKey<String>('admin_confirm_save_btn'),
          onPressed: () => Navigator.of(context).pop(
            _OfficialSaveDecision(
              saveAsNewVersion: _saveAsNewVersion,
              changeNote: _noteCtrl.text,
            ),
          ),
          icon: const Icon(Icons.check, size: 18),
          label: Text(
            widget.isNewSong
                ? s.t('Publish', 'Opublikuj')
                : s.t('Save official update', 'Zapisz aktualizację'),
          ),
        ),
      ],
    );
  }
}

/// Modal bottom sheet displaying recorded backend [AdminSongHistoryEntry]
/// snapshots for an official song with line-by-line diffs and 1-tap revert.
class AdminSongHistorySheet extends ConsumerStatefulWidget {
  const AdminSongHistorySheet({super.key, required this.song});

  final Song song;

  @override
  ConsumerState<AdminSongHistorySheet> createState() =>
      _AdminSongHistorySheetState();
}

class _AdminSongHistorySheetState extends ConsumerState<AdminSongHistorySheet> {
  bool _loading = true;
  bool _reverting = false;
  String? _error;
  List<AdminSongHistoryEntry> _entries = const [];
  int _selectedIdx = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref
          .read(adminServiceProvider)
          .listSongHistory(widget.song.id);
      if (!mounted) return;
      setState(() {
        _entries = list;
        _selectedIdx = 0;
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

  Future<void> _revertTo(AdminSongHistoryEntry entry, String target) async {
    final s = AppStrings.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('Revert official song?', 'Przywrócić oficjalną piosenkę?')),
        content: Text(
          s.t(
            'This will restore the official catalog song to the selected snapshot and record a new catalog revision.',
            'Przywróci oficjalną piosenkę do wybranej wersji i zapisze nową rewizję katalogu.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.t('Revert', 'Przywróć')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() {
      _reverting = true;
      _error = null;
    });
    try {
      final reverted = await ref
          .read(adminServiceProvider)
          .revertSongToHistory(
            widget.song.id,
            entry.id,
            target: target,
          );
      await ref
          .read(libraryControllerProvider.notifier)
          .applyOfficialSongUpsert(reverted);
      unawaited(
        ref.read(libraryControllerProvider.notifier).syncCatalog(silent: true),
      );
      if (!mounted) return;
      Navigator.of(context).pop(reverted);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _reverting = false;
        _error = e.toString();
      });
    }
  }

  String _actionLabel(AppStrings s, String action) {
    return switch (action) {
      'create' => s.t('Created', 'Utworzono'),
      'approve_proposal' => s.t('Approved proposal', 'Zatwierdzona propozycja'),
      'revert' => s.t('Reverted', 'Przywrócono'),
      _ => s.t('Updated', 'Zaktualizowano'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        builder: (context, scrollCtrl) {
          if (_loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, style: TextStyle(color: colorScheme.error)),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: Text(s.retryLabel),
                    ),
                  ],
                ),
              ),
            );
          }
          if (_entries.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  s.t(
                    'No recorded updates yet for this song.',
                    'Brak zapisanych aktualizacji dla tej piosenki.',
                  ),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
          }

          final selected =
              _entries[_selectedIdx.clamp(0, _entries.length - 1)];

          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(
                s.t('Official Update History', 'Historia aktualizacji'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _entries.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final e = _entries[idx];
                    final rev = e.catalogRevision != null
                        ? 'rev ${e.catalogRevision}'
                        : formatShortDateTime(e.createdAt);
                    return ChoiceChip(
                      label: Text('${_actionLabel(s, e.action)} · $rev'),
                      selected: idx == _selectedIdx,
                      onSelected: (_) => setState(() => _selectedIdx = idx),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_actionLabel(s, selected.action)}'
                        '${selected.catalogRevision != null ? ' · rev #${selected.catalogRevision}' : ''}'
                        '${selected.adminTokenName != null ? ' · ${selected.adminTokenName}' : ''}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (selected.createdAt != null)
                        Text(
                          formatShortDateTime(selected.createdAt),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (selected.changeNote.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(selected.changeNote),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (selected.beforeContent != null &&
                  selected.afterContent != null) ...[
                Text(
                  s.t('Diff recorded in this update', 'Zmiany zapisane w tej aktualizacji'),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                LineDiffView(
                  oldText: selected.beforeContent!,
                  newText: selected.afterContent!,
                  maxHeight: 280,
                ),
              ] else if (selected.afterContent != null) ...[
                Text(
                  s.t('Published content snapshot', 'Zapisana treść'),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                Container(
                  constraints: const BoxConstraints(maxHeight: 260),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      selected.afterContent!,
                      style: const TextStyle(
                        fontFamily: 'RobotoMono',
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (selected.beforeSnapshot != null)
                    OutlinedButton.icon(
                      key: const ValueKey<String>('admin_revert_before_btn'),
                      onPressed: _reverting
                          ? null
                          : () => unawaited(_revertTo(selected, 'before')),
                      icon: const Icon(Icons.undo, size: 18),
                      label: Text(
                        s.t('Revert to before', 'Przywróć stan sprzed zmiany'),
                      ),
                    ),
                  FilledButton.tonalIcon(
                    onPressed: _reverting
                        ? null
                        : () => unawaited(_revertTo(selected, 'after')),
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(
                      s.t('Restore this snapshot', 'Przywróć tę wersję'),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
