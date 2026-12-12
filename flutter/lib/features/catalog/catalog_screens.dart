import 'package:material_ui/material_ui.dart';

class _ShellPlaceholderPage extends StatelessWidget {
  const _ShellPlaceholderPage({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: colorScheme.primary),
              const SizedBox(height: 16),
              Text(title, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TopSongsScreen extends StatelessWidget {
  const TopSongsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      key: const PageStorageKey<String>('tab_top_list'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: 30,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final rank = index + 1;
        return ListTile(
          leading: CircleAvatar(child: Text('$rank')),
          title: Text('Top Song #$rank'),
          subtitle: const Text('Catalog sync arrives in Phase 2'),
          trailing: const Icon(Icons.chevron_right),
        );
      },
    );
  }
}

class SongSearchScreen extends StatelessWidget {
  const SongSearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          const TextField(
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search songs, artists, or lyrics...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: Center(
              child: Text(
                'Instant search with diacritic folding arrives in Phase 4.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ArtistsScreen extends StatelessWidget {
  const ArtistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      key: const PageStorageKey<String>('tab_artists_list'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: 26,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final letter = String.fromCharCode('A'.codeUnitAt(0) + index);
        return ListTile(
          leading: CircleAvatar(child: Text(letter)),
          title: Text('Artists · $letter'),
          subtitle: const Text('Multi-artist catalog tree arrives in Phase 4'),
        );
      },
    );
  }
}

class LatestSongsScreen extends StatelessWidget {
  const LatestSongsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      key: const PageStorageKey<String>('tab_latest_list'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: 20,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) => ListTile(
        leading: const Icon(Icons.music_note_outlined),
        title: Text('Latest Update #${index + 1}'),
        subtitle: const Text('Incremental API v2 revision feed arrives in Phase 2'),
      ),
    );
  }
}

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _ShellPlaceholderPage(
      title: 'Playlists',
      subtitle: 'Local playlists, drag-reorder, and unified sharing arrive in Phases 4 & 7.',
      icon: Icons.queue_music_outlined,
    );
  }
}

class FavouritesScreen extends StatelessWidget {
  const FavouritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _ShellPlaceholderPage(
      title: 'Favourites',
      subtitle: 'Starred songs with v1 migration arrive in Phases 1 & 4.',
      icon: Icons.star_outline,
    );
  }
}

class OpenHistoryScreen extends StatelessWidget {
  const OpenHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _ShellPlaceholderPage(
      title: 'History',
      subtitle: 'Last 50 opened songs arrive in Phase 4.',
      icon: Icons.history,
    );
  }
}
