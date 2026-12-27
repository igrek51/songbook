import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/chords/chords.dart';
import '../../core/models/enums.dart';
import '../../l10n/app_strings.dart';
import '../catalog/library_controller.dart';
import '../settings/app_rating_sheet.dart';
import 'chord_diagram_painters.dart';

String instrumentLabel(ChordsInstrument instrument, [AppStrings? strings]) {
  final s = strings ?? const AppStrings(Locale('en'));
  return switch (instrument) {
    ChordsInstrument.guitar => s.t('Guitar', 'Gitara'),
    ChordsInstrument.ukulele => s.t('Ukulele', 'Ukulele'),
    ChordsInstrument.mandolin => s.t('Mandolin', 'Mandolina'),
    ChordsInstrument.piano => s.t('Piano', 'Pianino'),
  };
}

/// Modal bottom sheet showing chord diagrams for all unique chords in a song
/// (or jumping directly to [initialChord] when tapped inside lyrics).
Future<void> showSongChordsSheet(
  BuildContext context,
  WidgetRef ref, {
  required List<String> uniqueChords,
  String? initialChord,
  ChordsInstrument? initialInstrument,
  bool showDetectorLink = true,
}) async {
  unawaited(
    ref
        .read(libraryControllerProvider.notifier)
        .recordRatingMilestone(RatingMilestones.chordDiagrams),
  );
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return _SongChordsSheetBody(
        uniqueChords: uniqueChords,
        initialChord: initialChord,
        initialInstrument: initialInstrument,
        showDetectorLink: showDetectorLink,
      );
    },
  );
}

class _SongChordsSheetBody extends ConsumerStatefulWidget {
  const _SongChordsSheetBody({
    required this.uniqueChords,
    this.initialChord,
    this.initialInstrument,
    this.showDetectorLink = true,
  });

  final List<String> uniqueChords;
  final String? initialChord;
  final ChordsInstrument? initialInstrument;
  final bool showDetectorLink;

  @override
  ConsumerState<_SongChordsSheetBody> createState() =>
      _SongChordsSheetBodyState();
}

const List<Note> _kChromaticRoots = [
  Note.c,
  Note.cSharp,
  Note.d,
  Note.dSharp,
  Note.e,
  Note.f,
  Note.fSharp,
  Note.g,
  Note.gSharp,
  Note.a,
  Note.bFlat,
  Note.b,
];

List<String> _searchChordDiagramsAcrossAllRoots({
  required ChordsInstrument instrument,
  required ChordsNotation notation,
  required bool forceSharp,
  required String query,
}) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const [];
  final exact = <String>[];
  final startsWith = <String>[];
  final contains = <String>[];
  final seen = <String>{};

  for (final root in _kChromaticRoots) {
    for (final eng in ChordDiagramsRepository.listChordsForRoot(
      instrument,
      root,
    )) {
      if (!seen.add(eng)) continue;
      final engLower = eng.toLowerCase();
      final dispLower = ChordDiagramsRepository.toDisplayChordName(
        eng,
        targetNotation: notation,
        forceSharp: forceSharp,
      ).toLowerCase();

      if (engLower == needle || dispLower == needle) {
        exact.add(eng);
      } else if (engLower.startsWith(needle) || dispLower.startsWith(needle)) {
        startsWith.add(eng);
      } else if (engLower.contains(needle) || dispLower.contains(needle)) {
        contains.add(eng);
      }
    }
  }
  return [...exact, ...startsWith, ...contains];
}

class _SongChordsSheetBodyState extends ConsumerState<_SongChordsSheetBody> {
  late String _selectedChord;
  final ScrollController _chordsStripController = ScrollController();
  final TextEditingController _manualController = TextEditingController();
  final Map<String, GlobalKey> _chordChipKeys = {};
  String _manualQuery = '';
  String? _selectedManualEnglishChord;
  ChordsInstrument? _instrumentOverride;

  @override
  void initState() {
    super.initState();
    _instrumentOverride = widget.initialInstrument;
    final initial = _normalizeInitialChord(widget.initialChord);
    if (initial.isNotEmpty) {
      _selectedChord = initial;
    } else if (widget.uniqueChords.isNotEmpty) {
      _selectedChord = widget.uniqueChords.first;
    } else {
      _selectedChord = '';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollSelectedChordIntoView(animate: false);
    });
  }

  /// Ensures an externally passed [initialChord] containing progression
  /// separators like `Am-Em-Am` or `Em(-Am)` resolves to a clean single chord.
  String _normalizeInitialChord(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    if (widget.uniqueChords.contains(trimmed)) return trimmed;
    final notation = ref.read(libraryControllerProvider).settings.chordsNotation;
    for (final candidateNotation in <ChordsNotation>{
      notation,
      ChordsNotation.english,
    }) {
      final fragments = ChordParser(candidateNotation).parseChordFragments(
        trimmed,
        <String>{},
      );
      for (final cf in fragments) {
        if (cf.type == ChordFragmentType.singleChord ||
            cf.type == ChordFragmentType.compoundChord) {
          return cf.text;
        }
      }
    }
    return trimmed;
  }

  @override
  void dispose() {
    _chordsStripController.dispose();
    _manualController.dispose();
    super.dispose();
  }

  void _scrollSelectedChordIntoView({bool animate = true}) {
    if (!mounted) return;
    final key = _chordChipKeys[_selectedChord];
    final chipContext = key?.currentContext;
    if (chipContext == null) return;
    unawaited(
      Scrollable.ensureVisible(
        chipContext,
        alignment: 0.5,
        duration: animate ? const Duration(milliseconds: 220) : Duration.zero,
        curve: Curves.easeOutCubic,
      ),
    );
  }

  GlobalKey _keyForChord(String chord) =>
      _chordChipKeys.putIfAbsent(chord, GlobalKey.new);

  ({String chordName, ChordsNotation sourceNotation}) _resolveManualSelection({
    required String trimmedQuery,
    required List<String> matches,
    required ChordsInstrument instrument,
    required ChordsNotation notation,
    required bool forceSharp,
  }) {
    if (_selectedManualEnglishChord != null &&
        matches.contains(_selectedManualEnglishChord)) {
      return (
        chordName: ChordDiagramsRepository.toDisplayChordName(
          _selectedManualEnglishChord!,
          targetNotation: notation,
          forceSharp: forceSharp,
        ),
        sourceNotation: notation,
      );
    }

    // Check if the typed chord directly matches a diagram in the user's
    // notation or English (covers enharmonics like Dbmaj7 and slash chords).
    if (ChordDiagramsRepository.hasDiagram(
      trimmedQuery,
      instrument: instrument,
      sourceNotation: notation,
    )) {
      return (chordName: trimmedQuery, sourceNotation: notation);
    }
    if (notation != ChordsNotation.english &&
        ChordDiagramsRepository.hasDiagram(
          trimmedQuery,
          instrument: instrument,
          sourceNotation: ChordsNotation.english,
        )) {
      return (
        chordName: ChordDiagramsRepository.toDisplayChordName(
          trimmedQuery,
          targetNotation: notation,
          forceSharp: forceSharp,
        ),
        sourceNotation: notation,
      );
    }

    if (matches.isNotEmpty) {
      return (
        chordName: ChordDiagramsRepository.toDisplayChordName(
          matches.first,
          targetNotation: notation,
          forceSharp: forceSharp,
        ),
        sourceNotation: notation,
      );
    }

    return (chordName: trimmedQuery, sourceNotation: notation);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final settings = library.settings;
    final activeInstrument = _instrumentOverride ?? settings.chordsInstrument;
    final trimmedManual = _manualQuery.trim();
    final isManualLookup = trimmedManual.isNotEmpty;

    final manualMatches = isManualLookup
        ? _searchChordDiagramsAcrossAllRoots(
            instrument: activeInstrument,
            notation: settings.chordsNotation,
            forceSharp: settings.forceSharpNotes,
            query: trimmedManual,
          )
        : const <String>[];

    final manualSelection = isManualLookup
        ? _resolveManualSelection(
            trimmedQuery: trimmedManual,
            matches: manualMatches,
            instrument: activeInstrument,
            notation: settings.chordsNotation,
            forceSharp: settings.forceSharpNotes,
          )
        : null;

    final songChords = <String>[
      if (_selectedChord.isNotEmpty &&
          !widget.uniqueChords.contains(_selectedChord))
        _selectedChord,
      ...widget.uniqueChords,
    ];

    final activeChordName = isManualLookup
        ? manualSelection!.chordName
        : _selectedChord;
    final activeNotation = isManualLookup
        ? manualSelection!.sourceNotation
        : settings.chordsNotation;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.drawerChordDiagrams,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (widget.showDetectorLink)
                    Tooltip(
                      message: s.t(
                        'Open Chord Detector',
                        'Otwórz rozpoznawanie akordów',
                      ),
                      child: TextButton.icon(
                        key: const ValueKey<String>(
                          'song_chords_open_detector_btn',
                        ),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        icon: const Icon(Icons.touch_app_outlined, size: 18),
                        label: Text(s.t('Detector', 'Rozpoznaj')),
                        onPressed: () {
                          final router = GoRouter.maybeOf(context);
                          final navigator = Navigator.of(context);
                          navigator.pop();
                          if (router != null) {
                            unawaited(
                              router.push(
                                '${AppRoutes.chordDiagrams}?tab=detector',
                              ),
                            );
                          } else {
                            unawaited(
                              navigator.push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const ChordDiagramsScreen(initialTab: 1),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  if (activeInstrument != ChordsInstrument.piano)
                    IconButton(
                      tooltip:
                          settings.chordDiagramStyle ==
                              ChordDiagramStyle.vertical
                          ? s.t(
                              'Switch to horizontal fretboard',
                              'Przełącz na poziomy gryf',
                            )
                          : s.t(
                              'Switch to vertical fretboard',
                              'Przełącz na pionowy gryf',
                            ),
                      icon: Icon(
                        settings.chordDiagramStyle ==
                                ChordDiagramStyle.horizontal
                            ? Icons.stay_current_landscape_outlined
                            : Icons.stay_current_portrait_outlined,
                      ),
                      onPressed: () {
                        final nextStyle =
                            settings.chordDiagramStyle ==
                                ChordDiagramStyle.vertical
                            ? ChordDiagramStyle.horizontal
                            : ChordDiagramStyle.vertical;
                        unawaited(
                          ref
                              .read(libraryControllerProvider.notifier)
                              .updateSettings(
                                settings.copyWith(chordDiagramStyle: nextStyle),
                              ),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final inst in ChordsInstrument.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(instrumentLabel(inst, s)),
                          selected: activeInstrument == inst,
                          onSelected: (_) {
                            setState(() => _instrumentOverride = inst);
                            unawaited(
                              ref
                                  .read(libraryControllerProvider.notifier)
                                  .updateSettings(
                                    settings.copyWith(chordsInstrument: inst),
                                  ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('song-chords-manual-input'),
                controller: _manualController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 20),
                  hintText: s.t(
                    'Type any chord (e.g. C#maj7)...',
                    'Wpisz dowolny akord (np. C#maj7)...',
                  ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: _manualQuery.isEmpty
                      ? null
                      : IconButton(
                          tooltip: s.t('Clear chord', 'Wyczyść akord'),
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _manualController.clear();
                            setState(() {
                              _manualQuery = '';
                              _selectedManualEnglishChord = null;
                            });
                          },
                        ),
                ),
                onChanged: (value) => setState(() {
                  _manualQuery = value;
                  _selectedManualEnglishChord = null;
                }),
              ),
              if (isManualLookup && manualMatches.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: manualMatches.length > 24
                        ? 24
                        : manualMatches.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final eng = manualMatches[index];
                      final display = ChordDiagramsRepository.toDisplayChordName(
                        eng,
                        targetNotation: settings.chordsNotation,
                        forceSharp: settings.forceSharpNotes,
                      );
                      final selected =
                          (_selectedManualEnglishChord == eng) ||
                          (_selectedManualEnglishChord == null &&
                              display.toLowerCase() ==
                                  activeChordName.toLowerCase());
                      return Center(
                        child: ChoiceChip(
                          label: Text(display),
                          selected: selected,
                          onSelected: (_) => setState(
                            () => _selectedManualEnglishChord = eng,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ] else if (!isManualLookup && songChords.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    controller: _chordsStripController,
                    scrollDirection: Axis.horizontal,
                    itemCount: songChords.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final chord = songChords[index];
                      return Center(
                        key: _keyForChord(chord),
                        child: ChoiceChip(
                          label: Text(chord),
                          selected: _selectedChord == chord,
                          onSelected: (_) {
                            setState(() => _selectedChord = chord);
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              _scrollSelectedChordIntoView();
                            });
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (activeChordName.isNotEmpty) ...[
                const SizedBox(height: 14),
                Center(
                  child: ChordDiagramViewer(
                    chordName: activeChordName,
                    instrument: activeInstrument,
                    sourceNotation: activeNotation,
                    diagramStyle: settings.chordDiagramStyle,
                    forceSharp: settings.forceSharpNotes,
                  ),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    s.t(
                      'No chords were recognized in this song. Type any chord name above to look it up.',
                      'Nie rozpoznano akordów w tej piosence. Wpisz nazwę akordu powyżej, aby go wyszukać.',
                    ),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-featured Chord Diagrams screen with two tabs:
/// 1. Browse all chords by instrument, root note, and variant suffix
/// 2. Interactive fretboard Chord Detector
class ChordDiagramsScreen extends ConsumerStatefulWidget {
  const ChordDiagramsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<ChordDiagramsScreen> createState() =>
      _ChordDiagramsScreenState();
}

class _ChordDiagramsScreenState extends ConsumerState<ChordDiagramsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  ChordsInstrument? _detectorInstrument;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    )..addListener(_handleTabChange);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref
            .read(libraryControllerProvider.notifier)
            .recordRatingMilestone(RatingMilestones.chordDiagrams),
      );
    });
  }

  void _handleTabChange() {
    if (!mounted) return;
    setState(() {});
    if (!_tabController.indexIsChanging) {
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        final currentUri = currentRouterUri(router);
        if (currentUri.path == AppRoutes.chordDiagrams) {
          final target = _tabController.index == 1
              ? '${AppRoutes.chordDiagrams}?tab=detector'
              : AppRoutes.chordDiagrams;
          if (currentUri.toString() != target) {
            router.replace<void>(target);
          }
        }
      }
    }
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_handleTabChange)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final settings = ref.watch(
      libraryControllerProvider.select((st) => st.settings),
    );
    final activeDetectorInstrument =
        _detectorInstrument ?? settings.chordsInstrument;
    final showOrientationToggle = _tabController.index == 1
        ? activeDetectorInstrument != ChordsInstrument.piano
        : settings.chordsInstrument != ChordsInstrument.piano;

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Songbook'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.drawerChordDiagrams),
        actions: [
          if (showOrientationToggle)
            IconButton(
              tooltip:
                  settings.chordDiagramStyle == ChordDiagramStyle.vertical
                  ? s.t(
                      'Switch to horizontal fretboard',
                      'Przełącz na poziomy gryf',
                    )
                  : s.t(
                      'Switch to vertical fretboard',
                      'Przełącz na pionowy gryf',
                    ),
              icon: Icon(
                settings.chordDiagramStyle == ChordDiagramStyle.horizontal
                    ? Icons.stay_current_landscape_outlined
                    : Icons.stay_current_portrait_outlined,
              ),
              onPressed: () {
                final nextStyle =
                    settings.chordDiagramStyle == ChordDiagramStyle.vertical
                    ? ChordDiagramStyle.horizontal
                    : ChordDiagramStyle.vertical;
                unawaited(
                  ref
                      .read(libraryControllerProvider.notifier)
                      .updateSettings(
                        settings.copyWith(chordDiagramStyle: nextStyle),
                      ),
                );
              },
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              icon: const Icon(Icons.grid_on),
              text: s.t('Browse', 'Przeglądaj'),
            ),
            Tab(
              icon: const Icon(Icons.touch_app_outlined),
              text: s.t('Detector', 'Rozpoznaj'),
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          const _ChordBrowserTab(),
          _ChordDetectorTab(
            onInstrumentChanged: (inst) {
              if (_detectorInstrument != inst && mounted) {
                setState(() => _detectorInstrument = inst);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _ChordBrowserTab extends ConsumerStatefulWidget {
  const _ChordBrowserTab();

  @override
  ConsumerState<_ChordBrowserTab> createState() => _ChordBrowserTabState();
}

class _ChordBrowserTabState extends ConsumerState<_ChordBrowserTab> {
  final TextEditingController _searchController = TextEditingController();
  Note _selectedRoot = Note.c;
  String? _selectedEnglishChord;
  String _filterQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final settings = ref.watch(
      libraryControllerProvider.select((st) => st.settings),
    );
    final instrument = settings.chordsInstrument;
    final notation = settings.chordsNotation;
    final query = _filterQuery.trim().toLowerCase();

    final filtered = query.isEmpty
        ? ChordDiagramsRepository.listChordsForRoot(instrument, _selectedRoot)
        : _searchChordDiagramsAcrossAllRoots(
            instrument: instrument,
            notation: notation,
            forceSharp: settings.forceSharpNotes,
            query: query,
          );

    final activeEnglish =
        (_selectedEnglishChord != null &&
            filtered.contains(_selectedEnglishChord))
        ? _selectedEnglishChord!
        : (filtered.isNotEmpty ? filtered.first : null);

    final activeDisplay = activeEnglish == null
        ? null
        : ChordDiagramsRepository.toDisplayChordName(
            activeEnglish,
            targetNotation: notation,
            forceSharp: settings.forceSharpNotes,
          );

    Widget buildInstrumentStrip() => Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final inst in ChordsInstrument.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(instrumentLabel(inst, s)),
                  selected: instrument == inst,
                  onSelected: (_) {
                    setState(() => _selectedEnglishChord = null);
                    unawaited(
                      ref
                          .read(libraryControllerProvider.notifier)
                          .updateSettings(
                            settings.copyWith(chordsInstrument: inst),
                          ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );

    Widget buildRootStrip() => SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final note in _kChromaticRoots)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(
                  ChordDiagramsRepository.toDisplayChordName(
                    ChordDiagramsRepository
                        .canonicalEnglishRoots[note.noteIndex],
                    targetNotation: notation,
                    forceSharp: settings.forceSharpNotes,
                  ),
                ),
                selected: query.isEmpty && _selectedRoot == note,
                onSelected: (_) {
                  _searchController.clear();
                  setState(() {
                    _selectedRoot = note;
                    _selectedEnglishChord = null;
                    _filterQuery = '';
                  });
                },
              ),
            ),
        ],
      ),
    );

    Widget buildSearchField() => Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search, size: 20),
          hintText: s.t(
            'Search chords (e.g. Am7, F#m, maj7, sus4)...',
            'Szukaj akordów (np. Am7, F#m, maj7, sus4)...',
          ),
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIcon: _filterQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: s.t('Clear search', 'Wyczyść wyszukiwanie'),
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _filterQuery = '';
                      _selectedEnglishChord = null;
                    });
                  },
                ),
        ),
        onChanged: (v) => setState(() {
          _filterQuery = v;
          _selectedEnglishChord = null;
        }),
      ),
    );

    Widget buildDiagramCard({EdgeInsets margin = const EdgeInsets.only(bottom: 16)}) {
      if (activeDisplay == null) return const SizedBox.shrink();
      return Card(
        margin: margin,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ChordDiagramViewer(
              chordName: activeDisplay,
              instrument: instrument,
              sourceNotation: notation,
              diagramStyle: settings.chordDiagramStyle,
              forceSharp: settings.forceSharpNotes,
            ),
          ),
        ),
      );
    }

    Widget buildVariantsGrid() {
      if (filtered.isEmpty) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Text(
              s.t(
                'No chord variants match that filter.',
                'Brak wariantów akordów pasujących do filtra.',
              ),
            ),
          ),
        );
      }
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final eng in filtered)
            ChoiceChip(
              label: Text(
                ChordDiagramsRepository.toDisplayChordName(
                  eng,
                  targetNotation: notation,
                  forceSharp: settings.forceSharpNotes,
                ),
              ),
              selected: eng == activeEnglish,
              onSelected: (_) => setState(() => _selectedEnglishChord = eng),
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 720;
        if (!isWide) {
          return Column(
            children: [
              buildInstrumentStrip(),
              buildRootStrip(),
              buildSearchField(),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (activeDisplay != null) buildDiagramCard(),
                    buildVariantsGrid(),
                  ],
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            buildInstrumentStrip(),
            const Divider(height: 1),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 340,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: activeDisplay != null
                          ? buildDiagramCard(margin: EdgeInsets.zero)
                          : const SizedBox.shrink(),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Column(
                      children: [
                        const SizedBox(height: 8),
                        buildRootStrip(),
                        buildSearchField(),
                        const Divider(height: 1),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.all(16),
                            children: [buildVariantsGrid()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ChordDetectorTab extends ConsumerStatefulWidget {
  const _ChordDetectorTab({this.onInstrumentChanged});

  final ValueChanged<ChordsInstrument>? onInstrumentChanged;

  @override
  ConsumerState<_ChordDetectorTab> createState() => _ChordDetectorTabState();
}

class _ChordDetectorTabState extends ConsumerState<_ChordDetectorTab> {
  static const int _visibleFrets = 5;
  static const Set<int> _singleInlayFrets = {3, 5, 7, 9};
  static const int _pianoOctaves = 2;
  static const int _pianoTotalSemitones = _pianoOctaves * 12; // 24 keys (C..B x2)
  static const List<int> _pianoWhiteSemitones = [
    0, 2, 4, 5, 7, 9, 11,
    12, 14, 16, 17, 19, 21, 23,
  ];
  static const List<int> _pianoBlackSemitones = [
    1, 3, 6, 8, 10,
    13, 15, 18, 20, 22,
  ];

  late ChordsInstrument _instrument;
  int _startFret = 1;
  late List<int> _frets;
  final Set<int> _pianoNotes = <int>{};

  @override
  void initState() {
    super.initState();
    _instrument = ref
        .read(libraryControllerProvider)
        .settings
        .chordsInstrument;
    _frets = _openFretsFor(_instrument);
  }

  List<int> _openFretsFor(ChordsInstrument inst) {
    final count = InstrumentSpec.forInstrument(inst)?.stringCount ?? 6;
    return List<int>.filled(count, 0);
  }

  void _switchInstrument(ChordsInstrument next) {
    if (next == _instrument) return;
    setState(() {
      _instrument = next;
      if (next != ChordsInstrument.piano) {
        final spec = InstrumentSpec.forInstrument(next)!;
        _startFret = 1;
        _frets = List<int>.filled(spec.stringCount, 0);
      }
    });
    widget.onInstrumentChanged?.call(next);
  }

  void _toggleFret(int stringIndex, int fret) {
    setState(() {
      if (_frets[stringIndex] == fret) {
        _frets[stringIndex] = 0;
      } else {
        _frets[stringIndex] = fret;
      }
    });
  }

  void _toggleOpenMuted(int stringIndex) {
    setState(() {
      _frets[stringIndex] = _frets[stringIndex] < 0 ? 0 : -1;
    });
  }

  void _openAll() {
    setState(() {
      _frets = List<int>.filled(_frets.length, 0);
    });
  }

  void _muteAll() {
    setState(() {
      _frets = List<int>.filled(_frets.length, -1);
    });
  }

  void _togglePianoKey(int semitone) {
    if (semitone < 0 || semitone >= _pianoTotalSemitones) return;
    setState(() {
      if (!_pianoNotes.remove(semitone)) {
        _pianoNotes.add(semitone);
      }
    });
  }

  void _clearPiano() {
    if (_pianoNotes.isEmpty) return;
    setState(_pianoNotes.clear);
  }

  String _formatPianoNoteLabel(
    int semitone,
    ChordsNotation notation, {
    required bool forceSharp,
  }) {
    final pc = ((semitone % 12) + 12) % 12;
    final note = indexToNote(
      pc,
      forceModifier: forceSharp ? NoteModifier.sharp : null,
    );
    return ChordNames.formatNoteName(notation, note, minor: false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final settings = ref.watch(
      libraryControllerProvider.select((st) => st.settings),
    );
    final isPiano = _instrument == ChordsInstrument.piano;
    final spec = isPiano ? null : InstrumentSpec.forInstrument(_instrument)!;
    final allMuted = !isPiano && _frets.every((f) => f < 0);
    final allOpen = !isPiano && _frets.every((f) => f == 0);
    final hasSelection = isPiano ? _pianoNotes.isNotEmpty : !allMuted;
    final matches = isPiano
        ? ChordDetector.detectFromNotes(
            notes: _pianoNotes,
            displayNotation: settings.chordsNotation,
            forceSharp: settings.forceSharpNotes,
          )
        : ChordDetector.detect(
            instrument: _instrument,
            frets: _frets,
            displayNotation: settings.chordsNotation,
            forceSharp: settings.forceSharpNotes,
          );
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dotColor = isDark ? const Color(0xFFFF6B6B) : const Color(0xFFD32F2F);
    final endFret = _startFret + _visibleFrets - 1;

    Widget buildControlsRow() => Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final inst in ChordsInstrument.values)
              ChoiceChip(
                label: Text(instrumentLabel(inst, s)),
                selected: _instrument == inst,
                onSelected: (_) => _switchInstrument(inst),
              ),
          ],
        ),
        if (isPiano)
          TextButton.icon(
            onPressed: _pianoNotes.isEmpty ? null : _clearPiano,
            icon: const Icon(Icons.clear_all, size: 18),
            label: Text(s.t('Clear', 'Wyczyść')),
          )
        else
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: allOpen ? null : _openAll,
                icon: const Icon(Icons.radio_button_unchecked, size: 16),
                label: Text(s.t('Open all', 'Otwórz wszystkie')),
              ),
              TextButton.icon(
                onPressed: allMuted ? null : _muteAll,
                icon: const Icon(Icons.clear_all, size: 18),
                label: Text(s.t('Mute all', 'Wycisz wszystkie')),
              ),
            ],
          ),
      ],
    );

    Widget buildTapHint() {
      final text = isPiano
          ? s.t(
              'Tap piano keys below to mark notes and recognize the chord.',
              'Dotknij klawiszy pianina poniżej, aby zaznaczyć dźwięki i rozpoznać akord.',
            )
          : s.t(
              'Tap frets on the fretboard to mark notes and recognize the chord. Tap ○ / × to toggle open or muted strings.',
              'Dotknij progów na gryfie, aby zaznaczyć dźwięki i rozpoznać akord. Dotknij ○ / ×, aby przełączać puste lub wytłumione struny.',
            );
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Container(
            key: const ValueKey<String>('detector_tap_hint'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: colorScheme.primary.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.touch_app_outlined,
                  size: 18,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget buildDetectedCard() => Card(
      key: const ValueKey<String>('detector_results_card'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              matches.isEmpty
                  ? (!hasSelection
                        ? s.t(
                            'No notes selected yet',
                            'Nie zaznaczono jeszcze dźwięków',
                          )
                        : s.t(
                            'No matching chord',
                            'Brak pasującego akordu',
                          ))
                  : s.t('Detected chords', 'Wykryte akordy'),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            if (matches.isEmpty)
              Text(
                isPiano
                    ? s.t(
                        'Select at least 2 keys on the piano.',
                        'Zaznacz co najmniej 2 klawisze na pianinie.',
                      )
                    : s.t(
                        'Mark at least 2 strings on the fretboard.',
                        'Zaznacz co najmniej 2 struny na gryfie.',
                      ),
                style: Theme.of(context).textTheme.bodyMedium,
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in matches)
                    ActionChip(
                      avatar: m.isExactVoicingMatch
                          ? const Icon(Icons.check_circle, size: 16)
                          : null,
                      label: Text(
                        m.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      onPressed: () => unawaited(
                        showSongChordsSheet(
                          context,
                          ref,
                          uniqueChords: [
                            for (final cand in matches) cand.displayName,
                          ],
                          initialChord: m.displayName,
                          initialInstrument: _instrument,
                          showDetectorLink: false,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                s.t(
                  'Notes: ${matches.first.soundingNotes.join(' · ')}',
                  'Dźwięki: ${matches.first.soundingNotes.join(' · ')}',
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    Widget buildPianoSection() {
      final borderColor = isDark
          ? const Color(0xFF2B2D36)
          : const Color(0xFF333333);
      final cLabel = _formatPianoNoteLabel(
        0,
        settings.chordsNotation,
        forceSharp: settings.forceSharpNotes,
      );
      final bLabel = _formatPianoNoteLabel(
        11,
        settings.chordsNotation,
        forceSharp: settings.forceSharpNotes,
      );

      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  s.t(
                    '2 octaves ($cLabel-$bLabel)',
                    '2 oktawy ($cLabel-$bLabel)',
                  ),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                Text(
                  s.t(
                    '${_pianoNotes.length} selected',
                    'Wybrano: ${_pianoNotes.length}',
                  ),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                const whiteCount = 14;
                final availW = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 420.0;
                final boardW = availW < 364.0
                    ? 364.0
                    : availW.clamp(364.0, 560.0);
                final boardH = (boardW * 0.34).clamp(142.0, 180.0);
                final whiteW = boardW / whiteCount;
                final blackW = whiteW * 0.64;
                final blackH = boardH * 0.60;

                final keyboard = SizedBox(
                  key: const ValueKey<String>('detector_piano_board'),
                  width: boardW,
                  height: boardH,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Stack(
                      children: [
                        // White keys (14 keys across 2 octaves)
                        for (var i = 0; i < _pianoWhiteSemitones.length; i++)
                          Builder(
                            builder: (context) {
                              final semitone = _pianoWhiteSemitones[i];
                              final selected = _pianoNotes.contains(semitone);
                              final label = _formatPianoNoteLabel(
                                semitone,
                                settings.chordsNotation,
                                forceSharp: settings.forceSharpNotes,
                              );
                              return Positioned(
                                left: i * whiteW,
                                top: 0,
                                width: whiteW,
                                height: boardH,
                                child: GestureDetector(
                                  key: ValueKey<String>(
                                    'detector_piano_key_$semitone',
                                  ),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _togglePianoKey(semitone),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? dotColor
                                          : const Color(0xFFFDFDFD),
                                      border: Border.all(
                                        color: borderColor,
                                        width: 0.9,
                                      ),
                                      borderRadius: const BorderRadius.vertical(
                                        bottom: Radius.circular(5),
                                      ),
                                    ),
                                    alignment: Alignment.bottomCenter,
                                    padding: const EdgeInsets.only(
                                      left: 1,
                                      right: 1,
                                      bottom: 8,
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: selected
                                              ? FontWeight.bold
                                              : FontWeight.w500,
                                          color: selected
                                              ? Colors.white
                                              : (semitone % 12 == 0
                                                    ? const Color(0xFF424752)
                                                    : const Color(0xFF8A919E)),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        // Black keys (10 keys across 2 octaves)
                        for (final semitone in _pianoBlackSemitones)
                          Builder(
                            builder: (context) {
                              final blackIdx =
                                  PianoVoicing.noteIndexToBlackIndex(semitone)!;
                              final left = (blackIdx + 1) * whiteW - blackW / 2;
                              final selected = _pianoNotes.contains(semitone);
                              final label = _formatPianoNoteLabel(
                                semitone,
                                settings.chordsNotation,
                                forceSharp: settings.forceSharpNotes,
                              );
                              return Positioned(
                                left: left,
                                top: 0,
                                width: blackW,
                                height: blackH,
                                child: GestureDetector(
                                  key: ValueKey<String>(
                                    'detector_piano_key_$semitone',
                                  ),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _togglePianoKey(semitone),
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF181920),
                                      borderRadius: BorderRadius.vertical(
                                        bottom: Radius.circular(4),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Color(0x40000000),
                                          blurRadius: 2,
                                          offset: Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                    padding: const EdgeInsets.all(1.5),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? dotColor
                                            : const Color(0xFF181920),
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              bottom: Radius.circular(3),
                                            ),
                                      ),
                                      alignment: Alignment.bottomCenter,
                                      padding: const EdgeInsets.only(
                                        left: 1,
                                        right: 1,
                                        bottom: 6,
                                      ),
                                      child: selected
                                          ? FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(
                                                label,
                                                maxLines: 1,
                                                style: const TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                );

                if (availW < 364.0) {
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: keyboard,
                  );
                }
                return Center(child: keyboard);
              },
            ),
          ],
        ),
      );
    }

    final isHorizontal =
        settings.chordDiagramStyle == ChordDiagramStyle.horizontal;

    Widget buildVerticalFretboard(InstrumentSpec spec) => Column(
      key: const ValueKey<String>('detector_fretboard_vertical'),
      mainAxisSize: MainAxisSize.min,
      children: [
        // String open/muted toggle row + out-of-window indicators
        Row(
          children: [
            const SizedBox(width: 34),
            for (var str = 0; str < spec.stringCount; str++)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final fret = _frets[str];
                    final isAboveWindow = fret > 0 && fret < _startFret;
                    final isBelowWindow = fret > endFret;
                    final indicatorText = fret < 0
                        ? '×'
                        : (fret == 0
                              ? '○'
                              : (isAboveWindow
                                    ? '↑$fret'
                                    : (isBelowWindow ? '$fret↓' : '$fret')));
                    return Tooltip(
                      message: isAboveWindow
                          ? s.t(
                              'Fretted at fret $fret (above visible frets)',
                              'Próg $fret (powyżej widocznych progów)',
                            )
                          : (isBelowWindow
                                ? s.t(
                                    'Fretted at fret $fret (below visible frets)',
                                    'Próg $fret (poniżej widocznych progów)',
                                  )
                                : s.t(
                                    'Toggle open / muted',
                                    'Przełącz pustą / wytłumioną strunę',
                                  )),
                      child: InkWell(
                        key: ValueKey<String>('detector_string_open_$str'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _toggleOpenMuted(str),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            children: [
                              Text(
                                indicatorText,
                                style: TextStyle(
                                  fontSize: (isAboveWindow || isBelowWindow)
                                      ? 14
                                      : 16,
                                  fontWeight: FontWeight.bold,
                                  color: fret < 0
                                      ? colorScheme.outline
                                      : (fret > 0
                                            ? dotColor
                                            : colorScheme.onSurface),
                                ),
                              ),
                              Text(
                                spec.stringLabels[str],
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
        // Nut / top bar
        Container(
          margin: const EdgeInsets.only(left: 34),
          height: _startFret == 1 ? 4 : 1.5,
          color: colorScheme.onSurface,
        ),
        // Interactive fret rows with subtle inlays on frets 3, 5, 7, 9, 12
        for (var row = 0; row < _visibleFrets; row++)
          Builder(
            builder: (context) {
              final fretNum = _startFret + row;
              final isSingleInlay = _singleInlayFrets.contains(fretNum);
              final isDoubleInlay = fretNum == 12;
              final inlayColor = colorScheme.outlineVariant.withValues(
                alpha: 0.35,
              );
              return Container(
                height: 52,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 34,
                      child: Center(
                        child: Text(
                          '$fretNum',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (isSingleInlay)
                            IgnorePointer(
                              child: Container(
                                width: 11,
                                height: 11,
                                decoration: BoxDecoration(
                                  color: inlayColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                          else if (isDoubleInlay)
                            IgnorePointer(
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  Container(
                                    width: 11,
                                    height: 11,
                                    decoration: BoxDecoration(
                                      color: inlayColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  Container(
                                    width: 11,
                                    height: 11,
                                    decoration: BoxDecoration(
                                      color: inlayColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          Row(
                            children: [
                              for (var str = 0; str < spec.stringCount; str++)
                                Expanded(
                                  child: InkWell(
                                    key: ValueKey<String>(
                                      'detector_cell_${str}_$fretNum',
                                    ),
                                    onTap: () => _toggleFret(str, fretNum),
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        Container(
                                          width: 1.8,
                                          color: colorScheme.outlineVariant,
                                        ),
                                        if (_frets[str] == fretNum)
                                          Container(
                                            width: 26,
                                            height: 26,
                                            decoration: BoxDecoration(
                                              color: dotColor,
                                              shape: BoxShape.circle,
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              '$fretNum',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );

    Widget buildHorizontalFretboard(InstrumentSpec spec) {
      const openColWidth = 56.0;
      const rowHeight = 42.0;
      final nutWidth = _startFret == 1 ? 4.0 : 1.5;
      final totalHeight = spec.stringCount * rowHeight;
      final inlayColor = colorScheme.outlineVariant.withValues(alpha: 0.35);

      return Column(
        key: const ValueKey<String>('detector_fretboard_horizontal'),
        mainAxisSize: MainAxisSize.min,
        children: [
          // Fret number header row
          Row(
            children: [
              SizedBox(width: openColWidth + nutWidth),
              for (var col = 0; col < _visibleFrets; col++)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${_startFret + col}',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(
            height: totalHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left column: string labels + open/muted toggles (highest string on top)
                SizedBox(
                  width: openColWidth,
                  child: Column(
                    children: [
                      for (var row = 0; row < spec.stringCount; row++)
                        SizedBox(
                          height: rowHeight,
                          child: Builder(
                            builder: (context) {
                              final str = spec.stringCount - 1 - row;
                              final fret = _frets[str];
                              final isLeftOfWindow =
                                  fret > 0 && fret < _startFret;
                              final isRightOfWindow = fret > endFret;
                              final indicatorText = fret < 0
                                  ? '×'
                                  : (fret == 0
                                        ? '○'
                                        : (isLeftOfWindow
                                              ? '←$fret'
                                              : (isRightOfWindow
                                                    ? '$fret→'
                                                    : '$fret')));
                              return Tooltip(
                                message: isLeftOfWindow
                                    ? s.t(
                                        'Fretted at fret $fret (left of visible frets)',
                                        'Próg $fret (na lewo od widocznych progów)',
                                      )
                                    : (isRightOfWindow
                                          ? s.t(
                                              'Fretted at fret $fret (right of visible frets)',
                                              'Próg $fret (na prawo od widocznych progów)',
                                            )
                                          : s.t(
                                              'Toggle open / muted',
                                              'Przełącz pustą / wytłumioną strunę',
                                            )),
                                child: InkWell(
                                  key: ValueKey<String>(
                                    'detector_string_open_$str',
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => _toggleOpenMuted(str),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        SizedBox(
                                          width: 18,
                                          child: Text(
                                            spec.stringLabels[str],
                                            style: Theme.of(
                                              context,
                                            ).textTheme.labelSmall,
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            indicatorText,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize:
                                                  (isLeftOfWindow ||
                                                      isRightOfWindow)
                                                  ? 13
                                                  : 16,
                                              fontWeight: FontWeight.bold,
                                              color: fret < 0
                                                  ? colorScheme.outline
                                                  : (fret > 0
                                                        ? dotColor
                                                        : colorScheme
                                                              .onSurface),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                // Vertical nut / left bar
                Container(
                  width: nutWidth,
                  color: colorScheme.onSurface,
                ),
                // Interactive fret columns with inlays on frets 3, 5, 7, 9, 12
                for (var col = 0; col < _visibleFrets; col++)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final fretNum = _startFret + col;
                        final isSingleInlay = _singleInlayFrets.contains(
                          fretNum,
                        );
                        final isDoubleInlay = fretNum == 12;
                        return Container(
                          decoration: BoxDecoration(
                            border: Border(
                              right: BorderSide(
                                color: colorScheme.outlineVariant,
                              ),
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (isSingleInlay)
                                IgnorePointer(
                                  child: Container(
                                    width: 11,
                                    height: 11,
                                    decoration: BoxDecoration(
                                      color: inlayColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                )
                              else if (isDoubleInlay)
                                IgnorePointer(
                                  child: Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      Container(
                                        width: 11,
                                        height: 11,
                                        decoration: BoxDecoration(
                                          color: inlayColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      Container(
                                        width: 11,
                                        height: 11,
                                        decoration: BoxDecoration(
                                          color: inlayColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              Column(
                                children: [
                                  for (
                                    var row = 0;
                                    row < spec.stringCount;
                                    row++
                                  )
                                    SizedBox(
                                      height: rowHeight,
                                      child: Builder(
                                        builder: (context) {
                                          final str =
                                              spec.stringCount - 1 - row;
                                          return InkWell(
                                            key: ValueKey<String>(
                                              'detector_cell_${str}_$fretNum',
                                            ),
                                            onTap: () =>
                                                _toggleFret(str, fretNum),
                                            child: Stack(
                                              alignment: Alignment.center,
                                              children: [
                                                Container(
                                                  height: 1.8,
                                                  color: colorScheme
                                                      .outlineVariant,
                                                ),
                                                if (_frets[str] == fretNum)
                                                  Container(
                                                    width: 26,
                                                    height: 26,
                                                    decoration: BoxDecoration(
                                                      color: dotColor,
                                                      shape: BoxShape.circle,
                                                    ),
                                                    alignment: Alignment.center,
                                                    child: Text(
                                                      '$fretNum',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    Widget buildFretboardSection(InstrumentSpec spec) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                s.t(
                  'Frets $_startFret-$endFret',
                  'Progi $_startFret-$endFret',
                ),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: s.t('Lower frets', 'Niższe progi'),
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _startFret > 1
                        ? () => setState(
                            () => _startFret = (_startFret - 1).clamp(1, 12),
                          )
                        : null,
                  ),
                  IconButton(
                    tooltip: s.t('Higher frets', 'Wyższe progi'),
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _startFret < 12
                        ? () => setState(
                            () => _startFret = (_startFret + 1).clamp(1, 12),
                          )
                        : null,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (isHorizontal)
            buildHorizontalFretboard(spec)
          else
            buildVerticalFretboard(spec),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 720;
        final pad = isWide ? 20.0 : 16.0;
        return ListView(
          padding: EdgeInsets.all(pad),
          children: [
            buildControlsRow(),
            SizedBox(height: isWide ? 12 : 8),
            buildTapHint(),
            SizedBox(height: isWide ? 12 : 8),
            Center(
              child: isPiano
                  ? buildPianoSection()
                  : buildFretboardSection(spec!),
            ),
            SizedBox(height: isWide ? 16 : 14),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: SizedBox(
                  width: double.infinity,
                  child: buildDetectedCard(),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
