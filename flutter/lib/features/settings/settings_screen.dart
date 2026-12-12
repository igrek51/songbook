import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/models/enums.dart';
import '../catalog/library_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final pureBlack = ref.watch(pureBlackThemeProvider);
    final notifier = ref.read(themeModeProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'Display & Theme',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_outlined),
                  label: Text('Dark'),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                  label: Text('Light'),
                ),
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.brightness_auto_outlined),
                  label: Text('System'),
                ),
              ],
              selected: {themeMode},
              onSelectionChanged: (selection) {
                final nextMode = selection.first;
                notifier.setThemeMode(nextMode);
                final pref = switch (nextMode) {
                  ThemeMode.dark => ColorSchemePreference.dark,
                  ThemeMode.light => ColorSchemePreference.bright,
                  ThemeMode.system => ColorSchemePreference.system,
                };
                final lib = ref.read(libraryControllerProvider);
                unawaited(
                  ref
                      .read(libraryControllerProvider.notifier)
                      .updateSettings(lib.settings.copyWith(colorScheme: pref)),
                );
              },
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.contrast_outlined),
            title: const Text('Pure black (AMOLED)'),
            subtitle: const Text('Use true black surfaces in dark mode'),
            value: pureBlack,
            onChanged: themeMode == ThemeMode.light
                ? null
                : (enabled) {
                    ref
                        .read(pureBlackThemeProvider.notifier)
                        .setPureBlack(enabled);
                    final lib = ref.read(libraryControllerProvider);
                    unawaited(
                      ref
                          .read(libraryControllerProvider.notifier)
                          .updateSettings(
                            lib.settings.copyWith(pureBlackDarkTheme: enabled),
                          ),
                    );
                  },
          ),
          const Divider(),
          const ListTile(
            leading: Icon(Icons.music_note_outlined),
            title: Text('Chords & Instruments'),
            subtitle: Text('Chord notation, instrument, and fretboard diagrams'),
          ),
          const ListTile(
            leading: Icon(Icons.sync_outlined),
            title: Text('Backup & CrossTrack'),
            subtitle: Text('Local backups, Google Drive sync, and v1 import'),
          ),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('About Songbook'),
            subtitle: Text('Free, open-source, and ad-free'),
          ),
        ],
      ),
    );
  }
}
