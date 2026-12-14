import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/chords/chords.dart';
import '../../core/models/enums.dart';
import '../catalog/library_controller.dart';
import 'chord_diagram_painters.dart';

String instrumentLabel(ChordsInstrument instrument) {
  return switch (instrument) {
    ChordsInstrument.guitar => 'Guitar',
    ChordsInstrument.ukulele => 'Ukulele',
    ChordsInstrument.mandolin => 'Mandolin',
    ChordsInstrument.piano => 'Piano',
  };
}

/// Modal bottom sheet showing chord diagrams for all unique chords in a song
/// (or jumping directly to [initialChord] when tapped inside lyrics).
Future<void> showSongChordsSheet(
  BuildContext context,
  WidgetRef ref, {
  required List<String> uniqueChords,
  String? initialChord,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return _SongChordsSheetBody(
        uniqueChords: uniqueChords,
        initialChord: initialChord,
      );
    },
  );
}

class _SongChordsSheetBody extends ConsumerStatefulWidget {
  const _SongChordsSheetBody({
    required this.uniqueChords,
    this.initialChord,
  });

  final List<String> uniqueChords;
  final String? initialChord;

  @override
  ConsumerState<_SongChordsSheetBody> createState() =>
      _SongChordsSheetBodyState();
}

class _SongChordsSheetBodyState extends ConsumerState<_SongChordsSheetBody> {
  late String _selectedChord;

  @override
  void initState() {
    super.initState();
    if (widget.initialChord != null && widget.initialChord!.trim().isNotEmpty) {
      _selectedChord = widget.initialChord!.trim();
    } else if (widget.uniqueChords.isNotEmpty) {
      _selectedChord = widget.uniqueChords.first;
    } else {
      _selectedChord = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    final settings = library.settings;
    final chords = <String>[
      if (_selectedChord.isNotEmpty &&
          !widget.uniqueChords.contains(_selectedChord))
        _selectedChord,
      ...widget.uniqueChords,
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Chord Diagrams',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (settings.chordsInstrument != ChordsInstrument.piano)
                    IconButton(
                      tooltip:
                          settings.chordDiagramStyle ==
                              ChordDiagramStyle.vertical
                          ? 'Switch to horizontal fretboard'
                          : 'Switch to vertical fretboard',
                      icon: Icon(
                        settings.chordDiagramStyle == ChordDiagramStyle.vertical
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
                          label: Text(instrumentLabel(inst)),
                          selected: settings.chordsInstrument == inst,
                          onSelected: (_) => unawaited(
                            ref
                                .read(libraryControllerProvider.notifier)
                                .updateSettings(
                                  settings.copyWith(chordsInstrument: inst),
                                ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (chords.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final chord in chords)
                      ChoiceChip(
                        label: Text(chord),
                        selected: _selectedChord == chord,
                        onSelected: (_) =>
                            setState(() => _selectedChord = chord),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Center(
                  child: ChordDiagramViewer(
                    chordName: _selectedChord,
                    instrument: settings.chordsInstrument,
                    sourceNotation: settings.chordsNotation,
                    diagramStyle: settings.chordDiagramStyle,
                    forceSharp: settings.forceSharpNotes,
                  ),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No chords were recognized in this song.',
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
class ChordDiagramsScreen extends ConsumerWidget {
  const ChordDiagramsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      libraryControllerProvider.select((s) => s.settings),
    );

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chord Diagrams'),
          actions: [
            if (settings.chordsInstrument != ChordsInstrument.piano)
              IconButton(
                tooltip:
                    settings.chordDiagramStyle == ChordDiagramStyle.vertical
                    ? 'Switch to horizontal fretboard'
                    : 'Switch to vertical fretboard',
                icon: Icon(
                  settings.chordDiagramStyle == ChordDiagramStyle.vertical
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
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.grid_view_outlined), text: 'Browse'),
              Tab(icon: Icon(Icons.touch_app_outlined), text: 'Detector'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_ChordBrowserTab(), _ChordDetectorTab()],
        ),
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
  static const List<Note> _chromaticRoots = [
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

  Note _selectedRoot = Note.c;
  String? _selectedEnglishChord;
  String _filterQuery = '';

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      libraryControllerProvider.select((s) => s.settings),
    );
    final instrument = settings.chordsInstrument;
    final notation = settings.chordsNotation;

    final allRootChords = ChordDiagramsRepository.listChordsForRoot(
      instrument,
      _selectedRoot,
    );
    final query = _filterQuery.trim().toLowerCase();
    final filtered = query.isEmpty
        ? allRootChords
        : allRootChords
              .where((eng) {
                final disp = ChordDiagramsRepository.toDisplayChordName(
                  eng,
                  targetNotation: notation,
                  forceSharp: settings.forceSharpNotes,
                );
                return eng.toLowerCase().contains(query) ||
                    disp.toLowerCase().contains(query);
              })
              .toList(growable: false);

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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final inst in ChordsInstrument.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(instrumentLabel(inst)),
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
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final note in _chromaticRoots)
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
                    selected: _selectedRoot == note,
                    onSelected: (_) => setState(() {
                      _selectedRoot = note;
                      _selectedEnglishChord = null;
                    }),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search, size: 20),
              hintText: 'Filter variants (e.g. maj7, sus4, add9)...',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _filterQuery = v),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (activeDisplay != null)
                Card(
                  margin: const EdgeInsets.only(bottom: 16),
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
                ),
              if (filtered.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('No chord variants match that filter.'),
                  ),
                )
              else
                Wrap(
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
                        onSelected: (_) =>
                            setState(() => _selectedEnglishChord = eng),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChordDetectorTab extends ConsumerStatefulWidget {
  const _ChordDetectorTab();

  @override
  ConsumerState<_ChordDetectorTab> createState() => _ChordDetectorTabState();
}

class _ChordDetectorTabState extends ConsumerState<_ChordDetectorTab> {
  ChordsInstrument _instrument = ChordsInstrument.guitar;
  int _startFret = 1;
  static const int _visibleFrets = 5;

  // Default to C major open shape on guitar so the detector is immediately informative.
  late List<int> _frets = [-1, 3, 2, 0, 1, 0];

  void _switchInstrument(ChordsInstrument next) {
    if (next == _instrument) return;
    final spec = InstrumentSpec.forInstrument(next)!;
    setState(() {
      _instrument = next;
      _startFret = 1;
      _frets = List<int>.filled(spec.stringCount, 0);
    });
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

  void _clearAll() {
    setState(() {
      _frets = List<int>.filled(_frets.length, -1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      libraryControllerProvider.select((s) => s.settings),
    );
    final spec = InstrumentSpec.forInstrument(_instrument)!;
    final matches = ChordDetector.detect(
      instrument: _instrument,
      frets: _frets,
      displayNotation: settings.chordsNotation,
      forceSharp: settings.forceSharpNotes,
    );
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dotColor = isDark ? const Color(0xFFFF6B6B) : const Color(0xFFD32F2F);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Guitar'),
                  selected: _instrument == ChordsInstrument.guitar,
                  onSelected: (_) =>
                      _switchInstrument(ChordsInstrument.guitar),
                ),
                ChoiceChip(
                  label: const Text('Ukulele'),
                  selected: _instrument == ChordsInstrument.ukulele,
                  onSelected: (_) =>
                      _switchInstrument(ChordsInstrument.ukulele),
                ),
                ChoiceChip(
                  label: const Text('Mandolin'),
                  selected: _instrument == ChordsInstrument.mandolin,
                  onSelected: (_) =>
                      _switchInstrument(ChordsInstrument.mandolin),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: _clearAll,
              icon: const Icon(Icons.clear_all, size: 18),
              label: const Text('Clear'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  matches.isEmpty ? 'Tap frets below to detect a chord' : 'Detected chords',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                if (matches.isEmpty)
                  Text(
                    'Mark at least 2 strings on the fretboard.',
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
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Notes: ${matches.first.soundingNotes.join(' · ')}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Frets $_startFret-${_startFret + _visibleFrets - 1}',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Lower frets',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _startFret > 1
                      ? () => setState(() => _startFret = (_startFret - 1).clamp(1, 12))
                      : null,
                ),
                IconButton(
                  tooltip: 'Higher frets',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _startFret < 12
                      ? () => setState(() => _startFret = (_startFret + 1).clamp(1, 12))
                      : null,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 4),
        // String open/muted toggle row
        Row(
          children: [
            const SizedBox(width: 34),
            for (var s = 0; s < spec.stringCount; s++)
              Expanded(
                child: InkWell(
                  key: ValueKey<String>('detector_string_open_$s'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _toggleOpenMuted(s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        Text(
                          _frets[s] < 0
                              ? '×'
                              : (_frets[s] == 0 ? '○' : '${_frets[s]}'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: _frets[s] < 0
                                ? colorScheme.outline
                                : (_frets[s] > 0
                                      ? dotColor
                                      : colorScheme.onSurface),
                          ),
                        ),
                        Text(
                          spec.stringLabels[s],
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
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
        // Interactive fret rows
        for (var row = 0; row < _visibleFrets; row++)
          Builder(
            builder: (context) {
              final fretNum = _startFret + row;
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
                    for (var s = 0; s < spec.stringCount; s++)
                      Expanded(
                        child: InkWell(
                          key: ValueKey<String>('detector_cell_${s}_$fretNum'),
                          onTap: () => _toggleFret(s, fretNum),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 1.8,
                                color: colorScheme.outlineVariant,
                              ),
                              if (_frets[s] == fretNum)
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
              );
            },
          ),
      ],
    );
  }
}
