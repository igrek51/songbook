import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';

class CustomSongsScreen extends ConsumerWidget {
  const CustomSongsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    if (library.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final customItems = [
      for (final song in library.customSongs) SongListItem.fromCustom(song),
    ];

    if (customItems.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.library_music_outlined,
                size: 48,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text('No personal songs yet', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                'Save a personal copy of any catalog song from its menu, or create new songs once the editor is ready.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      key: const PageStorageKey<String>('tab_custom_songs_list'),
      itemCount: customItems.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) => SongListTile(item: customItems[index]),
    );
  }
}
