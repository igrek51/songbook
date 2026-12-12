import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';

/// Initial readable Song Preview wired to Phase 3's [LyricsPipeline] so every
/// song in Phase 4 catalog/library screens opens cleanly. Upgraded in Phase 5
/// with CustomPainter canvas, autoscroll, vector diagrams, and quick panels.
class SongPreviewScreen extends ConsumerStatefulWidget {
  const SongPreviewScreen({
    super.key,
    required this.songId,
    required this.isCustom,
  });

  final String songId;
  final bool isCustom;

  @override
  ConsumerState<SongPreviewScreen> createState() => _SongPreviewScreenState();
}

class _SongPreviewScreenState extends ConsumerState<SongPreviewScreen> {
  int _transposition = 0;
  int _selectedVersionIndex = 0;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    final refItem = SongRef(songId: widget.songId, isCustom: widget.isCustom);
    final item = library.resolveRef(refItem);

    if (item == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Song')),
        body: const Center(child: Text('Song not found in local catalog.')),
      );
    }

    final versions = item.publicSong?.versions ?? const <SongVersion>[];
    final version = versions.isNotEmpty
        ? versions[_selectedVersionIndex.clamp(0, versions.length - 1)]
        : null;
    final rawContent = version?.content ?? item.customSong?.content ?? '';
    final sourceNotation =
        version?.chordsNotation ??
        item.customSong?.chordsNotation ??
        ChordsNotation.english;
    final targetNotation = library.settings.chordsNotation;
    final isFav = library.isFavourite(item.ref);

    final pipelineResult = const LyricsPipeline().process(
      content: rawContent,
      separateTabs: version?.tabs,
      sourceNotation: sourceNotation,
      targetNotation: targetNotation,
      displayStyle: ChordsDisplayStyle.chordsInline,
      screenWRelative: 100.0,
      measurer: const MonospaceTextMeasurer(),
      transposition: _transposition,
      forceSharps: library.settings.forceSharpNotes,
    );

    final colorScheme = Theme.of(context).colorScheme;
    final chordColor = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFFF5252)
        : const Color(0xFFD32F2F);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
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
          IconButton(
            tooltip: isFav ? 'Remove from favourites' : 'Add to favourites',
            icon: Icon(isFav ? Icons.star : Icons.star_outline),
            onPressed: () => unawaited(
              ref
                  .read(libraryControllerProvider.notifier)
                  .toggleFavourite(item.ref),
            ),
          ),
          IconButton(
            tooltip: 'Song info',
            icon: const Icon(Icons.info_outline),
            onPressed: () => unawaited(showSongDetailsDialog(context, item)),
          ),
        ],
      ),
      body: Column(
        children: [
          Material(
            color: colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Text(
                    'Transpose: ${_transposition >= 0 ? '+$_transposition' : '$_transposition'}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  IconButton(
                    tooltip: 'Transpose -1',
                    icon: const Icon(Icons.remove_circle_outline, size: 20),
                    onPressed: () => setState(
                      () => _transposition = (_transposition - 1) % 12,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reset transposition',
                    icon: const Icon(Icons.restart_alt, size: 20),
                    onPressed: _transposition == 0
                        ? null
                        : () => setState(() => _transposition = 0),
                  ),
                  IconButton(
                    tooltip: 'Transpose +1',
                    icon: const Icon(Icons.add_circle_outline, size: 20),
                    onPressed: () => setState(
                      () => _transposition = (_transposition + 1) % 12,
                    ),
                  ),
                  const Spacer(),
                  if (versions.length > 1)
                    DropdownButton<int>(
                      value: _selectedVersionIndex.clamp(0, versions.length - 1),
                      underline: const SizedBox.shrink(),
                      items: [
                        for (var i = 0; i < versions.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text('v${versions[i].versionNumber}'),
                          ),
                      ],
                      onChanged: (idx) {
                        if (idx != null) {
                          setState(() => _selectedVersionIndex = idx);
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SelectionArea(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: pipelineResult.transposed.lines.length,
                itemBuilder: (context, index) {
                  final line = pipelineResult.transposed.lines[index];
                  if (line.isTab) {
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Text(
                        line.displayString(),
                        style: const TextStyle(
                          fontFamily: 'RobotoMono',
                          fontSize: 14,
                        ),
                      ),
                    );
                  }
                  if (line.fragments.isEmpty) {
                    return const SizedBox(height: 14);
                  }
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text.rich(
                      TextSpan(
                        style: TextStyle(
                          fontFamily: library.settings.fontFamily.fontFamily,
                          fontSize: library.settings.fontSize,
                          height: 1.35,
                        ),
                        children: [
                          for (final frag in line.fragments)
                            switch (frag.type) {
                              LyricsTextType.chords => TextSpan(
                                text: ' ${frag.text} ',
                                style: TextStyle(
                                  color: chordColor,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              LyricsTextType.comment => TextSpan(
                                text: frag.text,
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                              _ => TextSpan(text: frag.text),
                            },
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
