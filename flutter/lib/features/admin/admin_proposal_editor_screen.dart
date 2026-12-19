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
import '../editor/song_editor_screen.dart';
import '../preview/lyrics_canvas.dart';
import 'admin_artist_picker.dart';
import 'admin_service.dart';

/// Launches the full-screen Proposal Review & Edit Workspace.
/// Returns `true` when the proposal was saved, approved, rejected, or deleted.
Future<bool?> openAdminProposalReviewScreen(
  BuildContext context, {
  required AdminProposal proposal,
  Song? originalSong,
}) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => AdminProposalEditorScreen(
        proposal: proposal,
        originalSong: originalSong,
      ),
    ),
  );
}

/// Full-screen Admin Proposal Review & Edit Workspace:
/// edit title, artists, metadata, and lyrics/chords with live preview, diff vs
/// original, AI Composer, duplicate song detection, draft save, reviewer note,
/// reject, and approve-after-modifications.
class AdminProposalEditorScreen extends ConsumerStatefulWidget {
  const AdminProposalEditorScreen({
    super.key,
    required this.proposal,
    this.originalSong,
  });

  final AdminProposal proposal;
  final Song? originalSong;

  @override
  ConsumerState<AdminProposalEditorScreen> createState() =>
      _AdminProposalEditorScreenState();
}

class _AdminProposalEditorScreenState
    extends ConsumerState<AdminProposalEditorScreen> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _langCtrl;
  late final TextEditingController _rankCtrl;
  late final TextEditingController _contentCtrl;
  late final TextEditingController _reviewerNoteCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _tagsCtrl;
  final LyricsCanvasController _previewController = LyricsCanvasController();

  late List<Artist> _selectedArtists;
  String? _initialArtistSearch;
  Song? _targetSong;
  String _versionMode = 'replace_default';
  int? _key;
  int? _capo;
  late ChordsNotation _notation;

  bool _metadataExpanded = true;
  int _mobilePane = 0; // 0 = Edit, 1 = Preview, 2 = Diff
  int _wideRightPane = 0; // 0 = Preview, 1 = Diff
  bool _busy = false;
  String? _error;
  final List<String> _undoStack = <String>[];

  @override
  void initState() {
    super.initState();
    final p = widget.proposal;
    _targetSong = widget.originalSong;
    _titleCtrl = TextEditingController(text: p.title);
    _langCtrl = TextEditingController(text: p.language ?? '');
    _rankCtrl = TextEditingController();
    _contentCtrl = TextEditingController(text: p.content);
    _reviewerNoteCtrl = TextEditingController(text: p.reviewerNote ?? '');
    _authorCtrl = TextEditingController(
      text: p.metadata['author']?.toString() ?? '',
    );
    final rawTags = p.metadata['tags'];
    _tagsCtrl = TextEditingController(
      text: rawTags is List ? rawTags.map((e) => e.toString()).join(', ') : '',
    );

    final rawKey = p.metadata['key'];
    _key = rawKey is num ? rawKey.toInt() : null;
    final rawCapo = p.metadata['capo'];
    _capo = rawCapo is num && rawCapo.toInt() > 0 ? rawCapo.toInt() : null;
    final rawNot = p.metadata['chords_notation'];
    _notation = (rawNot is num ? ChordsNotation.fromId(rawNot.toInt()) : null) ??
        ChordsNotation.english;

    final library = ref.read(libraryControllerProvider);
    final allArtists = collectCatalogArtists(library);
    if (widget.originalSong != null && widget.originalSong!.artists.isNotEmpty) {
      _selectedArtists = List<Artist>.of(widget.originalSong!.artists);
    } else {
      final matched = matchProposalArtists(p.artist, allArtists);
      _selectedArtists = List<Artist>.of(matched.matched);
      if (matched.unmatched.isNotEmpty) {
        _initialArtistSearch = matched.unmatched.join(', ');
      }
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _langCtrl.dispose();
    _rankCtrl.dispose();
    _contentCtrl.dispose();
    _reviewerNoteCtrl.dispose();
    _authorCtrl.dispose();
    _tagsCtrl.dispose();
    _previewController.dispose();
    super.dispose();
  }

  void _pushUndo() {
    if (_undoStack.isEmpty || _undoStack.last != _contentCtrl.text) {
      _undoStack.add(_contentCtrl.text);
      if (_undoStack.length > 30) _undoStack.removeAt(0);
    }
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final prev = _undoStack.removeLast();
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: prev,
        selection: TextSelection.collapsed(offset: prev.length),
      );
    });
  }

  void _applyContentTransform(String Function(String current) transform) {
    _pushUndo();
    final next = transform(_contentCtrl.text);
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  void _wrapSelectionWithBrackets() {
    _pushUndo();
    final text = _contentCtrl.text;
    final sel = _contentCtrl.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = start == end
        ? '${text.substring(0, start)}[]${text.substring(end)}'
        : '${text.substring(0, start)}[${text.substring(start, end)}]${text.substring(end)}';
    final cursor = start == end ? start + 1 : end + 2;
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: cursor),
      );
    });
  }

  void _transposeContent(int semitones) {
    final settings = ref.read(libraryControllerProvider).settings;
    final t = ChordsEditorTransformer(
      chordsNotation: _notation,
      forceSharpNotes: settings.forceSharpNotes,
      trimWhitespaces: settings.trimWhitespaces,
    );
    _applyContentTransform((current) => t.transposeLyrics(current, semitones));
  }

  Future<void> _openAiHelper() async {
    final forceSharps = ref
        .read(libraryControllerProvider)
        .settings
        .forceSharpNotes;
    final artistDisplay = _selectedArtists.isNotEmpty
        ? _selectedArtists.map((a) => a.name).join(', ')
        : (_initialArtistSearch ?? widget.proposal.artist ?? '');
    await showAiChordHelperSheet(
      context,
      title: _titleCtrl.text,
      artist: artistDisplay,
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
        _applyContentTransform((_) => formatted);
        if (!mounted) return;
        if (warning != null && warning.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(warning)),
          );
        }
      },
    );
  }

  Map<String, Object?> _buildMergedMetadata() {
    final next = Map<String, Object?>.of(widget.proposal.metadata);
    next['chords_notation'] = _notation.id;
    if (_key != null && _key! >= 0 && _key! <= 11) {
      next['key'] = _key;
    } else {
      next.remove('key');
    }
    if (_capo != null && _capo! >= 1 && _capo! <= 12) {
      next['capo'] = _capo;
    } else {
      next.remove('capo');
    }
    final author = _authorCtrl.text.trim();
    if (author.isNotEmpty) {
      next['author'] = author;
    } else {
      next.remove('author');
    }
    final tags = _tagsCtrl.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    if (tags.isNotEmpty) {
      next['tags'] = tags;
    } else {
      next.remove('tags');
    }
    return next;
  }

  Future<void> _saveDraft() async {
    final s = AppStrings.of(context);
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(
        () => _error = s.t('Title cannot be empty.', 'Tytuł nie może być pusty.'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final artistText = _selectedArtists.isNotEmpty
          ? _selectedArtists.map((a) => a.name).join(', ')
          : (_initialArtistSearch ?? widget.proposal.artist);
      await ref
          .read(adminServiceProvider)
          .updateProposal(
            widget.proposal.id,
            title: title,
            artist: artistText,
            content: _contentCtrl.text,
            language: _langCtrl.text.trim().isEmpty
                ? null
                : _langCtrl.text.trim().toLowerCase(),
            metadata: _buildMergedMetadata(),
            reviewerNote: _reviewerNoteCtrl.text.trim(),
            originalSongId: _targetSong?.id,
          );
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t('Saved proposal draft edits', 'Zapisano zmiany w propozycji'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _approveProposal() async {
    final s = AppStrings.of(context);
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(
        () => _error = s.t('Title cannot be empty.', 'Tytuł nie może być pusty.'),
      );
      return;
    }
    final rawRank = _rankCtrl.text.trim().replaceAll(',', '.');
    double? parsedRank;
    if (rawRank.isNotEmpty) {
      parsedRank = double.tryParse(rawRank);
      if (parsedRank == null) {
        setState(
          () => _error = s.t(
            'Rank must be a valid number.',
            'Ranking musi być poprawną liczbą.',
          ),
        );
        return;
      }
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final artistIds = _selectedArtists.isNotEmpty
          ? _selectedArtists.map((a) => a.id).toList()
          : null;
      final fallbackArtist = artistIds == null
          ? (_initialArtistSearch ?? widget.proposal.artist)
          : null;
      await ref
          .read(adminServiceProvider)
          .approveProposal(
            widget.proposal.id,
            title: title,
            artist: fallbackArtist,
            artistIds: artistIds,
            content: _contentCtrl.text,
            language: _langCtrl.text.trim().isEmpty
                ? null
                : _langCtrl.text.trim().toLowerCase(),
            rank: parsedRank,
            metadata: _buildMergedMetadata(),
            reviewerNote: _reviewerNoteCtrl.text.trim().isEmpty
                ? null
                : _reviewerNoteCtrl.text.trim(),
            targetSongId: _targetSong?.id,
            versionMode: _versionMode,
          );
      unawaited(
        ref.read(libraryControllerProvider.notifier).syncCatalog(silent: true),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _rejectProposal() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(adminServiceProvider)
          .rejectProposal(
            widget.proposal.id,
            reviewerNote: _reviewerNoteCtrl.text.trim().isEmpty
                ? null
                : _reviewerNoteCtrl.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _deleteProposal() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(adminServiceProvider).deleteProposal(widget.proposal.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final settings = library.settings;
    final colorScheme = Theme.of(context).colorScheme;
    final p = widget.proposal;

    // Detect potential duplicate official song when not yet linked to a target song.
    final artistForDupCheck = _selectedArtists.isNotEmpty
        ? _selectedArtists.first.name
        : (_initialArtistSearch ?? p.artist ?? '');
    final duplicateMatch = _targetSong == null
        ? findOfficialCatalogSongMatch(
            library.publicSongs,
            title: _titleCtrl.text,
            artist: artistForDupCheck,
          )
        : null;

    final diffOldText = _targetSong?.defaultVersion?.content ?? p.content;
    final diffHeading = _targetSong != null
        ? s.t(
            'Diff vs official "${_targetSong!.title}"',
            'Zmiany względem oficjalnej "${_targetSong!.title}"',
          )
        : s.t(
            'Diff vs submitted proposal',
            'Zmiany względem przesłanej propozycji',
          );

    Widget buildEditorPane() => Padding(
      padding: const EdgeInsets.all(10),
      child: TextField(
        key: const ValueKey<String>('admin_proposal_content_field'),
        controller: _contentCtrl,
        enabled: !_busy,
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
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.all(12),
          hintText: s.t('Lyrics & chords...', 'Tekst i chwyty...'),
        ),
        onChanged: (_) => setState(() {}),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(diffHeading, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          Expanded(
            child: LineDiffView(
              oldText: diffOldText,
              newText: _contentCtrl.text,
              maxHeight: 900,
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('Review & Edit Proposal', 'Przegląd i edycja propozycji')),
        actions: [
          IconButton(
            tooltip: s.t('Save draft edits', 'Zapisz zmiany robocze'),
            icon: const Icon(Icons.save_outlined),
            onPressed: _busy ? null : () => unawaited(_saveDraft()),
          ),
          IconButton(
            tooltip: s.deleteLabel,
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy ? null : () => unawaited(_deleteProposal()),
          ),
        ],
      ),
      body: Column(
        children: [
          if (duplicateMatch != null)
            Material(
              color: colorScheme.tertiaryContainer.withValues(alpha: 0.65),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.t(
                          'Official catalog already has "${duplicateMatch.title}" (${duplicateMatch.artistsDisplay}). Link this proposal to update it instead?',
                          'Katalog ma już "${duplicateMatch.title}" (${duplicateMatch.artistsDisplay}). Powiązać z tą piosenką?',
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _targetSong = duplicateMatch;
                              if (duplicateMatch.artists.isNotEmpty) {
                                _selectedArtists = List<Artist>.of(
                                  duplicateMatch.artists,
                                );
                              }
                            }),
                      child: Text(s.t('Link song', 'Powiąż')),
                    ),
                  ],
                ),
              ),
            ),
          // Collapsible proposal metadata header
          Material(
            color: colorScheme.surfaceContainerLow,
            child: InkWell(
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
                      _targetSong != null
                          ? Icons.sync_alt
                          : Icons.add_circle_outline,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _targetSong != null
                            ? s.t(
                                'Updating official: "${_targetSong!.title}"',
                                'Aktualizacja oficjalnej: "${_targetSong!.title}"',
                              )
                            : s.t(
                                'New catalog song: "${_titleCtrl.text.trim()}"',
                                'Nowa piosenka w katalogu: "${_titleCtrl.text.trim()}"',
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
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
                            ? s.t('Hide details', 'Ukryj szczegóły')
                            : s.t('Details', 'Szczegóły'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_metadataExpanded) _buildMetadataSection(context, s, settings),
          const Divider(height: 1),
          // Chord toolbar
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              children: [
                ActionChip(
                  avatar: const Icon(Icons.code, size: 16),
                  label: const Text('[ ]'),
                  onPressed: _busy ? null : _wrapSelectionWithBrackets,
                ),
                const SizedBox(width: 6),
                ActionChip(
                  label: const Text('-1'),
                  onPressed: _busy ? null : () => _transposeContent(-1),
                ),
                const SizedBox(width: 6),
                ActionChip(
                  label: const Text('+1'),
                  onPressed: _busy ? null : () => _transposeContent(1),
                ),
                const SizedBox(width: 6),
                ActionChip(
                  avatar: const Icon(Icons.auto_awesome, size: 16),
                  label: Text(s.t('AI Composer', 'Kompozytor AI')),
                  onPressed: _busy ? null : () => unawaited(_openAiHelper()),
                ),
                if (_undoStack.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  ActionChip(
                    avatar: const Icon(Icons.undo, size: 16),
                    label: Text(s.t('Undo', 'Cofnij')),
                    onPressed: _busy ? null : _undo,
                  ),
                ],
              ],
            ),
          ),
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
                                        label: Text(
                                          s.t('Live Preview', 'Podgląd'),
                                        ),
                                      ),
                                      ButtonSegment(
                                        value: 1,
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
                          ButtonSegment(value: 0, label: Text(s.editLabel)),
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
          const Divider(height: 1),
          // Bottom review action bar (reviewer note + Reject / Save draft / Approve)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    Text(
                      _error!,
                      style: TextStyle(color: colorScheme.error, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey<String>(
                            'admin_proposal_reviewer_note_field',
                          ),
                          controller: _reviewerNoteCtrl,
                          enabled: !_busy,
                          decoration: InputDecoration(
                            labelText: s.t(
                              'Reviewer note (visible to submitter)',
                              'Notatka recenzenta (widoczna dla autora)',
                            ),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        key: const ValueKey<String>('admin_proposal_reject_btn'),
                        onPressed: _busy
                            ? null
                            : () => unawaited(_rejectProposal()),
                        icon: const Icon(Icons.close, size: 18),
                        label: Text(s.t('Reject', 'Odrzuć')),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        key: const ValueKey<String>(
                          'admin_proposal_approve_btn',
                        ),
                        onPressed: _busy
                            ? null
                            : () => unawaited(_approveProposal()),
                        icon: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check, size: 18),
                        label: Text(
                          s.t('Approve & Publish', 'Zatwierdź i opublikuj'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetadataSection(
    BuildContext context,
    AppStrings s,
    AppSettings settings,
  ) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 280),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey<String>('admin_proposal_title_field'),
              controller: _titleCtrl,
              enabled: !_busy,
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
              enabled: !_busy,
              onChanged: (next) => setState(() {
                _selectedArtists = next;
                _initialArtistSearch = null;
              }),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _langCtrl,
                    enabled: !_busy,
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
                    enabled: !_busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: s.t('Rank (opt)', 'Ranking (opc)'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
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
                    onChanged: _busy ? null : (v) => setState(() => _key = v),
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
                          child: Text('$fret'),
                        ),
                    ],
                    onChanged: _busy ? null : (v) => setState(() => _capo = v),
                  ),
                ),
              ],
            ),
            if (_targetSong != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SegmentedButton<String>(
                      segments: [
                        ButtonSegment(
                          value: 'replace_default',
                          label: Text(
                            s.t('Update default version', 'Nadpisz domyślną'),
                          ),
                        ),
                        ButtonSegment(
                          value: 'new_version',
                          label: Text(
                            s.t('Attach as new version', 'Dodaj nową wersję'),
                          ),
                        ),
                      ],
                      selected: {_versionMode},
                      onSelectionChanged: (sel) =>
                          setState(() => _versionMode = sel.first),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _targetSong = null),
                    child: Text(s.t('Create new instead', 'Utwórz nową')),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final quickNote in [
                  s.t('Fixed chords & formatting', 'Poprawiono chwyty i formatowanie'),
                  s.t('Duplicate song already in catalog', 'Duplikat — piosenka jest już w katalogu'),
                  s.t('Missing chords in [brackets]', 'Brak chwytów w [nawiasach]'),
                  s.t('Incomplete lyrics', 'Niekompletny tekst'),
                ])
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(quickNote, style: const TextStyle(fontSize: 11.5)),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _reviewerNoteCtrl.text = quickNote),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
