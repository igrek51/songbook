import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/keyboard_shortcuts_dialog.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/logging/app_log_buffer.dart';
import '../../core/models/models.dart';
import '../../core/storage/device_identity_service.dart';
import '../../core/storage/migration/legacy_backup_codec.dart';
import '../../core/storage/storage_providers.dart';
import '../../l10n/app_strings.dart';
import '../../platform/drive_oauth_helper.dart';
import '../../platform/platform_bridge.dart';
import '../account/account_service.dart';
import '../admin/admin_service.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';
import '../editor/cross_track_sheet.dart';
import '../editor/drive_songs_sheet.dart';
import '../preview/chord_diagrams_screen.dart';
import '../preview/preview_panels.dart';
import '../secret/secret_commander.dart';
import 'backup_service.dart';

enum _SettingsCategory {
  display(
    title: 'Display & Reading',
    subtitle: 'Theme, pure black, fonts, chords layout, top bar shortcuts',
    icon: Icons.palette_outlined,
  ),
  chords(
    title: 'Chords & Instruments',
    subtitle: 'Chord notation, sharp notes, instrument, diagram orientation',
    icon: Icons.music_note_outlined,
  ),
  autoscroll(
    title: 'Autoscroll & Controls',
    subtitle: 'Scroll speed, auto-start, eye guide, volume & media keys',
    icon: Icons.speed_outlined,
  ),
  catalog(
    title: 'Catalog & Languages',
    subtitle: 'Language filter, lyrics search, catalog sync, random pool',
    icon: Icons.translate_outlined,
  ),
  backup(
    title: 'Backup, Sync & Account',
    subtitle: 'Nickname, CrossTrack, JSON & v1 .bak backups, Drive sync',
    icon: Icons.cloud_sync_outlined,
  ),
  about(
    title: 'About & Help',
    subtitle: 'Chord format guide, FOSS license, admin login, secret commands',
    icon: Icons.info_outline,
  );

  const _SettingsCategory({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;
}

class _SearchableSettingEntry {
  const _SearchableSettingEntry({
    required this.title,
    required this.subtitle,
    required this.keywords,
    required this.category,
  });

  final String title;
  final String subtitle;
  final String keywords;
  final _SettingsCategory category;
}

const List<_SearchableSettingEntry> _searchableEntries = [
  _SearchableSettingEntry(
    title: 'Theme (Dark / Light / System)',
    subtitle: 'Choose app appearance',
    keywords: 'theme dark light system color scheme',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    title: 'Pure black (AMOLED)',
    subtitle: 'Use true black surfaces in dark mode',
    keywords: 'amoled oled black dark',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    title: 'Font family & size',
    subtitle: 'Adjust lyrics and editor typography',
    keywords: 'font size roboto serif monospace text',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    title: 'Chords display style',
    subtitle: 'Chords above, inline, aligned right, chords/lyrics only',
    keywords: 'inline above right lyrics only chords display style',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    title: 'Preview top bar shortcuts',
    subtitle: 'Customize up to 4 buttons in song preview',
    keywords: 'toolbar top bar buttons random transpose autoscroll',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    title: 'Keep screen on',
    subtitle: 'Prevent screen sleep while reading songs',
    keywords: 'wake lock screen sleep stay awake',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    title: 'Chord notation',
    subtitle: 'English (B), German (H), Solfege, Dutch, Japanese',
    keywords: 'notation german english solfege h b',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    title: 'Instrument & fretboard diagrams',
    subtitle: 'Guitar, ukulele, mandolin, piano, vertical or horizontal',
    keywords: 'guitar ukulele mandolin piano diagrams orientation',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    title: 'Force sharp notes',
    subtitle: 'Prefer F# and C# over Gb and Db',
    keywords: 'sharps flats accidental',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    title: 'Autoscroll speed & behavior',
    subtitle: 'Default speed, per-song speed, auto-start, eye guide',
    keywords: 'scroll speed autoscroll eye focus auto advance',
    category: _SettingsCategory.autoscroll,
  ),
  _SearchableSettingEntry(
    title: 'Volume keys & headset button',
    subtitle: 'Control scrolling and next song with hardware keys',
    keywords: 'volume media button headphones remote',
    category: _SettingsCategory.autoscroll,
  ),
  _SearchableSettingEntry(
    title: 'Language filter & catalog sync',
    subtitle: 'Hide languages, sync official songs, full-text lyrics search',
    keywords: 'language polish english sync catalog search lyrics random',
    category: _SettingsCategory.catalog,
  ),
  _SearchableSettingEntry(
    title: 'Account nickname & device ID',
    subtitle: 'Manage anonymous device account or delete server data',
    keywords: 'account nickname profile gdpr delete server data',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    title: 'Portable JSON & v1 .bak backup',
    subtitle: 'Export, merge, restore backups, or import Android v1 .bak',
    keywords: 'backup export import restore migration bak json crosstrack drive',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    title: 'Chord format guide',
    subtitle: 'Learn how to format inline chords and tabs',
    keywords: 'tutorial guide format help',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    title: 'Admin login & secret commands',
    subtitle: 'Sign in with a scoped admin token or run power commands',
    keywords: 'admin token login secret commands console udid reset',
    category: _SettingsCategory.about,
  ),
];

/// Searchable 6-category hierarchical Settings home screen.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openCategory(_SettingsCategory category) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => _SettingsCategoryPage(category: category),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final trimmed = _query.trim().toLowerCase();
    final matches = trimmed.isEmpty
        ? const <_SearchableSettingEntry>[]
        : _searchableEntries
              .where(
                (e) =>
                    e.title.toLowerCase().contains(trimmed) ||
                    e.subtitle.toLowerCase().contains(trimmed) ||
                    e.keywords.contains(trimmed) ||
                    e.category.title.toLowerCase().contains(trimmed) ||
                    s.categoryTitle(e.category.name).toLowerCase().contains(
                      trimmed,
                    ),
              )
              .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: 'Back to Songbook',
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.settingsTitle),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: s.searchSettingsHint,
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: trimmed.isNotEmpty
                ? (matches.isEmpty
                      ? Center(
                          child: Text(
                            'No settings matching "$_query"',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        )
                      : ListView.separated(
                          itemCount: matches.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, idx) {
                            final item = matches[idx];
                            return ListTile(
                              leading: Icon(
                                item.category.icon,
                                color: colorScheme.primary,
                              ),
                              title: Text(item.title),
                              subtitle: Text(
                                '${item.category.title} · ${item.subtitle}',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _openCategory(item.category),
                            );
                          },
                        ))
                : ListView.separated(
                    itemCount: _SettingsCategory.values.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final cat = _SettingsCategory.values[idx];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: colorScheme.secondaryContainer,
                          foregroundColor: colorScheme.onSecondaryContainer,
                          child: Icon(cat.icon, size: 20),
                        ),
                        title: Text(s.categoryTitle(cat.name)),
                        subtitle: Text(s.categorySubtitle(cat.name)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openCategory(cat),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SettingsCategoryPage extends ConsumerWidget {
  const _SettingsCategoryPage({required this.category});

  final _SettingsCategory category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.categoryTitle(category.name))),
      body: switch (category) {
        _SettingsCategory.display => const _DisplaySettingsBody(),
        _SettingsCategory.chords => const _ChordsSettingsBody(),
        _SettingsCategory.autoscroll => const _AutoscrollSettingsBody(),
        _SettingsCategory.catalog => const _CatalogSettingsBody(),
        _SettingsCategory.backup => const _BackupAccountSettingsBody(),
        _SettingsCategory.about => const _AboutHelpSettingsBody(),
      },
    );
  }
}

class _DisplaySettingsBody extends ConsumerWidget {
  const _DisplaySettingsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final settings = library.settings;
    final themeMode = ref.watch(themeModeProvider);
    final pureBlack = ref.watch(pureBlackThemeProvider);

    void save(AppSettings next) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).updateSettings(next),
      );
    }

    final s = AppStrings.of(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _SectionLabel(s.appearanceSection),
        ListTile(
          leading: const Icon(Icons.language_outlined),
          title: Text(s.appLanguageLabel),
          trailing: DropdownButton<String>(
            value: const {'', 'en', 'pl'}.contains(settings.appLanguage)
                ? settings.appLanguage
                : '',
            underline: const SizedBox.shrink(),
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(s.languageSystemDefault),
              ),
              const DropdownMenuItem(value: 'en', child: Text('English')),
              const DropdownMenuItem(value: 'pl', child: Text('Polski')),
            ],
            onChanged: (v) {
              if (v != null) save(settings.copyWith(appLanguage: v));
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(
                value: ThemeMode.dark,
                icon: const Icon(Icons.dark_mode_outlined),
                label: Text(s.darkLabel),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: const Icon(Icons.light_mode_outlined),
                label: Text(s.lightLabel),
              ),
              ButtonSegment(
                value: ThemeMode.system,
                icon: const Icon(Icons.brightness_auto_outlined),
                label: Text(s.systemLabel),
              ),
            ],
            selected: {themeMode},
            onSelectionChanged: (selection) {
              final nextMode = selection.first;
              ref.read(themeModeProvider.notifier).setThemeMode(nextMode);
              final pref = switch (nextMode) {
                ThemeMode.dark => ColorSchemePreference.dark,
                ThemeMode.light => ColorSchemePreference.bright,
                ThemeMode.system => ColorSchemePreference.system,
              };
              save(settings.copyWith(colorScheme: pref));
            },
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.contrast_outlined),
          title: Text(s.pureBlackLabel),
          subtitle: Text(s.pureBlackSubtitle),
          value: pureBlack,
          onChanged: themeMode == ThemeMode.light
              ? null
              : (enabled) {
                  ref
                      .read(pureBlackThemeProvider.notifier)
                      .setPureBlack(enabled);
                  save(settings.copyWith(pureBlackDarkTheme: enabled));
                },
        ),
        const Divider(),
        _SectionLabel(s.typographySection),
        ListTile(
          title: const Text('Lyrics font'),
          trailing: DropdownButton<FontFamilyPreference>(
            value: settings.fontFamily,
            underline: const SizedBox.shrink(),
            items: [
              for (final f in FontFamilyPreference.values)
                DropdownMenuItem(value: f, child: Text(_fontLabel(f))),
            ],
            onChanged: (v) {
              if (v != null) save(settings.copyWith(fontFamily: v));
            },
          ),
        ),
        ListTile(
          title: const Text('Editor font'),
          trailing: DropdownButton<FontFamilyPreference>(
            value: settings.editorFontFamily,
            underline: const SizedBox.shrink(),
            items: [
              for (final f in FontFamilyPreference.values)
                DropdownMenuItem(value: f, child: Text(_fontLabel(f))),
            ],
            onChanged: (v) {
              if (v != null) save(settings.copyWith(editorFontFamily: v));
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              const Text('Default font size'),
              const Spacer(),
              Text('${settings.fontSize.round()} sp'),
            ],
          ),
        ),
        Slider(
          value: settings.fontSize.clamp(12, 34),
          min: 12,
          max: 34,
          divisions: 22,
          onChanged: (v) => save(settings.copyWith(fontSize: v)),
        ),
        ListTile(
          title: const Text('Chords display style'),
          trailing: DropdownButton<ChordsDisplayStyle>(
            value: settings.chordsDisplayStyle,
            underline: const SizedBox.shrink(),
            items: [
              for (final s in ChordsDisplayStyle.values)
                DropdownMenuItem(value: s, child: Text(displayStyleLabel(s))),
            ],
            onChanged: (v) {
              if (v != null) save(settings.copyWith(chordsDisplayStyle: v));
            },
          ),
        ),
        SwitchListTile(
          title: const Text('Horizontal scroll'),
          subtitle: const Text('Keep long lyric lines unwrapped instead of wrapping'),
          value: settings.horizontalScroll,
          onChanged: (v) => save(settings.copyWith(horizontalScroll: v)),
        ),
        SwitchListTile(
          title: const Text('Keep screen on'),
          subtitle: const Text('Prevent the screen from sleeping during song preview'),
          value: settings.keepScreenOn,
          onChanged: (v) => save(settings.copyWith(keepScreenOn: v)),
        ),
        SwitchListTile(
          title: const Text('Trim extra whitespace'),
          subtitle: const Text('Clean up trailing spaces and tabs when rendering lyrics'),
          value: settings.trimWhitespaces,
          onChanged: (v) => save(settings.copyWith(trimWhitespaces: v)),
        ),
        ListTile(
          title: const Text('Start screen'),
          subtitle: Text(_homeScreenLabel(settings.homeScreen)),
          trailing: DropdownButton<HomeScreenPreference>(
            value: settings.homeScreen,
            underline: const SizedBox.shrink(),
            items: [
              for (final h in HomeScreenPreference.values)
                DropdownMenuItem(value: h, child: Text(_homeScreenLabel(h))),
            ],
            onChanged: (v) {
              if (v != null) save(settings.copyWith(homeScreen: v));
            },
          ),
        ),
        const Divider(),
        const _SectionLabel('Preview Top Bar Shortcuts (up to 4)'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final action in PreviewTopBarAction.values)
                FilterChip(
                  label: Text(previewActionLabel(action)),
                  selected: settings.previewTopBarActions.contains(action),
                  onSelected: (selected) {
                    final next = List<PreviewTopBarAction>.of(
                      settings.previewTopBarActions,
                    );
                    if (selected) {
                      if (next.length >= 4) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Choose up to 4 top bar shortcuts.'),
                          ),
                        );
                        return;
                      }
                      next.add(action);
                    } else if (next.length > 1) {
                      next.remove(action);
                    }
                    save(settings.copyWith(previewTopBarActions: next));
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChordsSettingsBody extends ConsumerWidget {
  const _ChordsSettingsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(libraryControllerProvider).settings;
    void save(AppSettings next) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).updateSettings(next),
      );
    }

    return ListView(
      children: [
        ListTile(
          title: const Text('Chord notation'),
          subtitle: Text(chordsNotationLabel(settings.chordsNotation)),
          trailing: DropdownButton<ChordsNotation>(
            value: settings.chordsNotation,
            underline: const SizedBox.shrink(),
            items: [
              for (final n in ChordsNotation.values)
                DropdownMenuItem(value: n, child: Text(chordsNotationLabel(n))),
            ],
            onChanged: (v) {
              if (v != null) save(settings.copyWith(chordsNotation: v));
            },
          ),
        ),
        SwitchListTile(
          title: const Text('Force sharp notes'),
          subtitle: const Text('Display F#, C# instead of Gb, Db when transposing'),
          value: settings.forceSharpNotes,
          onChanged: (v) => save(settings.copyWith(forceSharpNotes: v)),
        ),
        const Divider(),
        ListTile(
          title: const Text('Instrument'),
          subtitle: Text(instrumentLabel(settings.chordsInstrument)),
          trailing: DropdownButton<ChordsInstrument>(
            value: settings.chordsInstrument,
            underline: const SizedBox.shrink(),
            items: [
              for (final inst in ChordsInstrument.values)
                DropdownMenuItem(value: inst, child: Text(instrumentLabel(inst))),
            ],
            onChanged: (v) {
              if (v != null) save(settings.copyWith(chordsInstrument: v));
            },
          ),
        ),
        ListTile(
          title: const Text('Chord diagram orientation'),
          trailing: SegmentedButton<ChordDiagramStyle>(
            segments: const [
              ButtonSegment(
                value: ChordDiagramStyle.vertical,
                label: Text('Vertical'),
              ),
              ButtonSegment(
                value: ChordDiagramStyle.horizontal,
                label: Text('Horizontal'),
              ),
            ],
            selected: {settings.chordDiagramStyle},
            onSelectionChanged: (s) =>
                save(settings.copyWith(chordDiagramStyle: s.first)),
          ),
        ),
        SwitchListTile(
          title: const Text('Restore transposition per song'),
          subtitle: const Text('Remember your transpose offset for each song'),
          value: settings.restoreTransposition,
          onChanged: (v) => save(settings.copyWith(restoreTransposition: v)),
        ),
      ],
    );
  }
}

class _AutoscrollSettingsBody extends ConsumerWidget {
  const _AutoscrollSettingsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(libraryControllerProvider).settings;
    void save(AppSettings next) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).updateSettings(next),
      );
    }

    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Row(
            children: [
              const Text('Default autoscroll speed'),
              const Spacer(),
              Text(settings.autoscrollSpeed.toStringAsFixed(2)),
            ],
          ),
        ),
        Slider(
          value: settings.autoscrollSpeed.clamp(0.05, 0.80),
          min: 0.05,
          max: 0.80,
          divisions: 30,
          onChanged: (v) => save(settings.copyWith(autoscrollSpeed: v)),
        ),
        SwitchListTile(
          title: const Text('Auto-adjust speed'),
          subtitle: const Text('Adapt scroll speed automatically when you nudge the screen'),
          value: settings.autoscrollSpeedAutoAdjustment,
          onChanged: (v) =>
              save(settings.copyWith(autoscrollSpeedAutoAdjustment: v)),
        ),
        SwitchListTile(
          title: const Text('Remember speed per song'),
          subtitle: const Text('Save custom scroll speed for each song individually'),
          value: settings.autoscrollIndividualSpeed,
          onChanged: (v) =>
              save(settings.copyWith(autoscrollIndividualSpeed: v)),
        ),
        SwitchListTile(
          title: const Text('Start automatically'),
          subtitle: const Text('Begin scrolling as soon as you open a song'),
          value: settings.autoscrollAutostart,
          onChanged: (v) => save(settings.copyWith(autoscrollAutostart: v)),
        ),
        SwitchListTile(
          title: const Text('Auto-advance to next song'),
          subtitle: const Text('Continue to the next playlist song when scroll finishes'),
          value: settings.autoscrollForwardNextSong,
          onChanged: (v) =>
              save(settings.copyWith(autoscrollForwardNextSong: v)),
        ),
        SwitchListTile(
          title: const Text('Show eye-focus guide line'),
          subtitle: const Text('Display a subtle horizontal reading line while scrolling'),
          value: settings.autoscrollShowEyeFocus,
          onChanged: (v) => save(settings.copyWith(autoscrollShowEyeFocus: v)),
        ),
        const Divider(),
        const _SectionLabel('Hardware Controls'),
        SwitchListTile(
          title: const Text('Volume buttons adjust speed'),
          subtitle: const Text('Use hardware volume up/down to speed up or slow down'),
          value: settings.autoscrollSpeedVolumeKeys,
          onChanged: (v) =>
              save(settings.copyWith(autoscrollSpeedVolumeKeys: v)),
        ),
        ListTile(
          title: const Text('Headset / media button'),
          trailing: DropdownButton<MediaButtonBehaviour>(
            value: settings.mediaButtonBehaviour,
            underline: const SizedBox.shrink(),
            items: [
              for (final b in MediaButtonBehaviour.values)
                DropdownMenuItem(value: b, child: Text(_mediaBehaviourLabel(b))),
            ],
            onChanged: (v) {
              if (v != null) save(settings.copyWith(mediaButtonBehaviour: v));
            },
          ),
        ),
        SwitchListTile(
          title: const Text('Swipe for random song'),
          subtitle: const Text(
            'Horizontal swipe opens another random song outside playlists',
          ),
          value: settings.swipeToRandomizeAgain,
          onChanged: (v) => save(settings.copyWith(swipeToRandomizeAgain: v)),
        ),
      ],
    );
  }
}

class _CatalogSettingsBody extends ConsumerWidget {
  const _CatalogSettingsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final settings = library.settings;
    final syncState = library.syncState;
    void save(AppSettings next) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).updateSettings(next),
      );
    }

    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.filter_list),
          title: const Text('Song languages'),
          subtitle: Text(
            settings.excludedLanguages.isEmpty
                ? 'Showing all catalog languages'
                : 'Hidden: ${settings.excludedLanguages.map((e) => e.toUpperCase()).join(', ')}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(showLanguageFilterSheet(context, ref)),
        ),
        SwitchListTile(
          title: const Text('Search inside song lyrics'),
          subtitle: const Text('Include full lyric text when searching the catalog'),
          value: settings.songLyricsSearch,
          onChanged: (v) => save(settings.copyWith(songLyricsSearch: v)),
        ),
        const Divider(),
        const _SectionLabel('Catalog Sync'),
        ListTile(
          leading: const Icon(Icons.sync),
          title: const Text('Sync song catalog now'),
          subtitle: Text(
            '${library.publicSongs.length} songs · catalog v${syncState.catalogVersion} · rev ${syncState.lastRevision}',
          ),
          trailing: library.isSyncing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : FilledButton.tonal(
                  onPressed: () async {
                    final res = await ref
                        .read(libraryControllerProvider.notifier)
                        .syncCatalog();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            res == null
                                ? 'Could not reach catalog server'
                                : 'Catalog up to date (rev ${res.syncState.lastRevision})',
                          ),
                        ),
                      );
                    }
                  },
                  child: const Text('Sync'),
                ),
        ),
        const Divider(),
        const _SectionLabel('Random Song'),
        SwitchListTile(
          title: const Text('Pick from favourites only'),
          value: settings.randomFavouriteSongsOnly,
          onChanged: (v) =>
              save(settings.copyWith(randomFavouriteSongsOnly: v)),
        ),
        SwitchListTile(
          title: const Text('Pick from playlists only'),
          value: settings.randomPlaylistSongs,
          onChanged: (v) => save(settings.copyWith(randomPlaylistSongs: v)),
        ),
      ],
    );
  }
}

class _BackupAccountSettingsBody extends ConsumerStatefulWidget {
  const _BackupAccountSettingsBody();

  @override
  ConsumerState<_BackupAccountSettingsBody> createState() =>
      _BackupAccountSettingsBodyState();
}

class _BackupAccountSettingsBodyState
    extends ConsumerState<_BackupAccountSettingsBody> {
  String _redactedDeviceId = '...';
  String _nickname = '';
  bool _driveSignedIn = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadInfo());
  }

  Future<void> _loadInfo() async {
    final identity = ref.read(deviceIdentityServiceProvider);
    final deviceId = await identity.getOrCreateDeviceId();
    final driveClient = ref.read(driveBackupClientProvider);
    await driveClient.resolveConfiguration();
    final driveSignedIn = await driveClient.isSignedIn();
    var nickname = '';
    try {
      final me = await ref.read(accountServiceProvider).getMe();
      nickname = me.displayName;
    } catch (_) {
      // Offline — keep empty.
    }
    if (!mounted) return;
    setState(() {
      _redactedDeviceId = DeviceIdentityService.redactSecret(deviceId);
      _nickname = nickname;
      _driveSignedIn = driveSignedIn;
    });
  }

  Future<void> _editNickname() async {
    final next = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _SimpleTextDialog(
        title: 'Account nickname',
        label: 'Display name (optional)',
        initialValue: _nickname,
        confirmLabel: 'Save',
      ),
    );
    if (next == null || !mounted) return;
    try {
      final updated = await ref
          .read(accountServiceProvider)
          .updateDisplayName(next);
      if (!mounted) return;
      setState(() => _nickname = updated.displayName);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nickname updated')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update nickname: $e')),
        );
      }
    }
  }

  Future<void> _exportPortableJson() async {
    final json = await ref
        .read(portableBackupServiceProvider)
        .exportPortableBackupJson();
    final bridge = ref.read(platformBridgeProvider);
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final suggested =
        'songbook-backup-${now.year}-${two(now.month)}-${two(now.day)}.json';

    if (bridge.supportsNativeFilePicker) {
      final saved = await bridge.saveTextFile(
        suggestedName: suggested,
        content: json,
      );
      if (saved && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved backup file ($suggested)')),
        );
        return;
      }
    }
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Portable backup JSON copied to clipboard'),
      ),
    );
  }

  Future<void> _importFromPickedFile() async {
    final bridge = ref.read(platformBridgeProvider);
    final picked = await bridge.pickOpenTextFile();
    if (picked == null || picked.content.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final lowerName = picked.name.toLowerCase();
      final isLegacyBak =
          lowerName.endsWith('.bak') ||
          lowerName.endsWith('.bak.txt') ||
          LegacyBackupCodec.isCompositeBackup(picked.content);
      final service = ref.read(portableBackupServiceProvider);
      final report = isLegacyBak
          ? await service.importLegacyV1Backup(picked.content, merge: true)
          : await service.importPortableBackupJson(picked.content, merge: true);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported "${picked.name}": ${report.customSongsCount} songs, ${report.playlistsCount} playlists.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('File import failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickSafBackupFolder() async {
    final bridge = ref.read(platformBridgeProvider);
    final uri = await bridge.pickBackupFolder();
    if (uri == null || uri.trim().isEmpty || !mounted) return;
    final settings = ref.read(libraryControllerProvider).settings;
    await ref
        .read(libraryControllerProvider.notifier)
        .updateSettings(
          settings.copyWith(
            localBackupFolderUri: uri,
            syncBackupAutomatically: true,
          ),
        );
    await _backupToLocalFolder(folderUri: uri);
  }

  Future<void> _backupToLocalFolder({String? folderUri}) async {
    final target =
        folderUri ?? ref.read(libraryControllerProvider).settings.localBackupFolderUri;
    if (target == null || target.isEmpty) return;
    setState(() => _busy = true);
    try {
      final json = await ref
          .read(portableBackupServiceProvider)
          .exportPortableBackupJson();
      final ok = await ref
          .read(platformBridgeProvider)
          .writeBackupToFolder(
            folderUri: target,
            filename: kDriveBackupFilename,
            content: json,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? 'Saved rolling backup to local folder'
                  : 'Could not write to local backup folder',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Folder backup failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreFromLocalFolder() async {
    final target = ref.read(libraryControllerProvider).settings.localBackupFolderUri;
    if (target == null || target.isEmpty) return;
    setState(() => _busy = true);
    try {
      final raw = await ref
          .read(platformBridgeProvider)
          .readBackupFromFolder(
            folderUri: target,
            filename: kDriveBackupFilename,
          );
      if (raw == null || raw.trim().isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No backup file found in the selected folder yet.'),
            ),
          );
        }
        return;
      }
      final report = await ref
          .read(portableBackupServiceProvider)
          .importPortableBackupJson(raw, merge: true);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Restored ${report.customSongsCount} songs and ${report.playlistsCount} playlists from folder.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Folder restore failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importPortableJsonDialog() async {
    final result = await showDialog<({String raw, bool merge})>(
      context: context,
      builder: (dialogContext) => const _ImportBackupDialog(
        title: 'Import Portable JSON Backup',
        hintText: 'Paste exported Songbook v2 JSON backup...',
      ),
    );
    if (result == null || result.raw.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final report = await ref
          .read(portableBackupServiceProvider)
          .importPortableBackupJson(result.raw, merge: result.merge);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${report.customSongsCount} custom songs, ${report.playlistsCount} playlists, ${report.favouritesCount} favourites.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importLegacyV1Dialog() async {
    final result = await showDialog<({String raw, bool merge})>(
      context: context,
      builder: (dialogContext) => const _ImportBackupDialog(
        title: 'Import Legacy Android v1 (.bak)',
        hintText: 'Paste the contents of your songbook-backup-*.bak file...',
      ),
    );
    if (result == null || result.raw.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final report = await ref
          .read(portableBackupServiceProvider)
          .importLegacyV1Backup(result.raw, merge: result.merge);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Migrated ${report.customSongsCount} songs, ${report.playlistsCount} playlists (${report.remappedLegacyCount} catalog links remapped).',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('v1 migration failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backupToDrive() async {
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(libraryControllerProvider.notifier)
          .syncWithDriveNow(forcePull: true);
      if (!mounted) return;
      final msg = result == null
          ? 'Google Drive sync already in progress.'
          : result.upToDate
          ? 'Google Drive is already up to date (${result.customSongsCount} custom songs).'
          : 'Synced with Google Drive (${result.customSongsCount} custom songs).';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Google Drive sync failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreFromDrive() async {
    setState(() => _busy = true);
    try {
      final raw = await ref
          .read(driveBackupClientProvider)
          .downloadBackupJson();
      if (raw == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No backup found in Google Drive / Songbook/'),
            ),
          );
        }
        return;
      }
      final report = await ref
          .read(portableBackupServiceProvider)
          .importPortableBackupJson(raw, merge: true);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Merged ${report.customSongsCount} songs and ${report.playlistsCount} playlists from Drive.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Drive restore failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteServerAccount() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete server account data?'),
        content: const Text(
          'This permanently deletes your anonymous account, feedback threads, and server shares. Your local songs on this device stay untouched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete server data'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await ref.read(accountServiceProvider).deleteMyAccount();
      if (mounted) {
        setState(() => _nickname = '');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Server account data deleted')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e')),
        );
      }
    }
  }

  Future<void> _signInWithGoogleDrive() async {
    final driveClient = ref.read(driveBackupClientProvider);
    final bridge = ref.read(platformBridgeProvider);
    setState(() => _busy = true);
    try {
      // On Linux desktop, run a local loopback OAuth callback server.
      final loopbackOk = await tryLoopbackDriveSignIn(
        driveClient: driveClient,
        bridge: bridge,
      );
      if (loopbackOk != null) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _driveSignedIn = loopbackOk;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              loopbackOk
                  ? 'Signed in to Google Drive.'
                  : 'Google Drive sign-in did not complete.',
            ),
          ),
        );
        return;
      }

      // On Web & Android, persist PKCE verifier and open browser OAuth URL.
      final webLocalRedirect =
          kIsWeb &&
              (Uri.base.host == '127.0.0.1' || Uri.base.host == 'localhost')
          ? '${Uri.base.origin}/app/'
          : 'https://songbook.igrek.dev/app/';
      final authUri = await driveClient.beginAuthorization(
        redirectUri: webLocalRedirect,
      );
      final opened = await bridge.openExternalUrl(authUri.toString());
      if (!opened) {
        await Clipboard.setData(ClipboardData(text: authUri.toString()));
      }
      if (!mounted) return;
      setState(() => _busy = false);

      final pasted = await showDialog<String>(
        context: context,
        builder: (dialogContext) => const _SimpleTextDialog(
          title: 'Finish Google Drive sign-in',
          label:
              'Paste redirect URL or authorization code (if not redirected automatically)',
          confirmLabel: 'Connect',
        ),
      );
      if (pasted == null || pasted.trim().isEmpty || !mounted) return;
      setState(() => _busy = true);
      final ok = await driveClient.completeAuthorizationWithCode(pasted);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _driveSignedIn = ok;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok ? 'Connected to Google Drive.' : 'Could not complete sign-in.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Google Drive sign-in failed: $e')),
        );
      }
    }
  }

  String _formatBackupTime(int ms) {
    if (ms <= 0) return 'Not backed up yet';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Last backup: ${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final driveClient = ref.watch(driveBackupClientProvider);
    final bridge = ref.watch(platformBridgeProvider);
    final settings = ref.watch(libraryControllerProvider).settings;
    final colorScheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (_busy) const LinearProgressIndicator(),
        const _SectionLabel('Device Account'),
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: const Text('Display nickname'),
          subtitle: Text(
            _nickname.isEmpty ? 'Not set (anonymous)' : _nickname,
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: _editNickname,
        ),
        ListTile(
          leading: const Icon(Icons.fingerprint),
          title: const Text('Anonymous device ID'),
          subtitle: Text(_redactedDeviceId),
        ),
        const Divider(),
        const _SectionLabel('Cross-Device Editing'),
        ListTile(
          leading: const Icon(Icons.sync_alt),
          title: const Text('CrossTrack Sync'),
          subtitle: const Text(
            'Sync custom songs across Android, Web, and Desktop via Google Drive or 24h guest code',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(showCrossTrackSheet(context, ref)),
        ),
        const Divider(),
        const _SectionLabel('Portable Backups & Migration'),
        ListTile(
          leading: const Icon(Icons.file_download_outlined),
          title: const Text('Export portable backup (JSON)'),
          subtitle: Text(
            bridge.supportsNativeFilePicker
                ? 'Save songbook-backup.json with all songs, playlists, favourites, and settings'
                : 'Copy all custom songs, playlists, favourites, tweaks, and settings',
          ),
          onTap: _exportPortableJson,
        ),
        if (bridge.supportsNativeFilePicker)
          ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: const Text('Import backup file (.json or v1 .bak)'),
            subtitle: const Text(
              'Pick a local backup file to merge into your library',
            ),
            onTap: _importFromPickedFile,
          ),
        ListTile(
          leading: const Icon(Icons.file_upload_outlined),
          title: const Text('Import portable backup (JSON)'),
          subtitle: const Text('Paste & merge or restore from an exported v2 backup'),
          onTap: _importPortableJsonDialog,
        ),
        ListTile(
          leading: const Icon(Icons.history_edu_outlined),
          title: const Text('Import legacy Android v1 backup (.bak)'),
          subtitle: const Text(
            'Migrate songs, playlists, favourites, and transpositions from Songbook v1',
          ),
          onTap: _importLegacyV1Dialog,
        ),
        if (bridge.supportsSafFolderBackup) ...[
          const Divider(),
          const _SectionLabel('Automatic Local Folder Backup'),
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: Text(
              settings.localBackupFolderUri == null
                  ? 'Choose local backup folder'
                  : 'Backup folder configured',
            ),
            subtitle: Text(
              settings.localBackupFolderUri ??
                  'Pick a visible folder (e.g. Documents/Songbook or Syncthing) for local backups',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickSafBackupFolder,
          ),
          if (settings.localBackupFolderUri != null) ...[
            SwitchListTile(
              title: const Text('Auto-backup to folder'),
              subtitle: const Text(
                'Keep songbook-backup-v2.json updated automatically',
              ),
              value: settings.syncBackupAutomatically,
              onChanged: (v) => unawaited(
                ref
                    .read(libraryControllerProvider.notifier)
                    .updateSettings(
                      settings.copyWith(syncBackupAutomatically: v),
                    ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.save_outlined),
              title: const Text('Back up to folder now'),
              onTap: () => unawaited(_backupToLocalFolder()),
            ),
            ListTile(
              leading: const Icon(Icons.restore_outlined),
              title: const Text('Restore & merge from folder'),
              onTap: _restoreFromLocalFolder,
            ),
          ],
        ],
        if (driveClient.isConfigured) ...[
          const Divider(),
          const _SectionLabel('Google Drive (Songbook/ folder)'),
          if (!_driveSignedIn)
            ListTile(
              leading: const Icon(Icons.add_to_drive),
              title: const Text('Sign in with Google'),
              subtitle: const Text(
                'Store backups directly in your visible Songbook/ Drive folder',
              ),
              trailing: FilledButton(
                onPressed: _busy ? null : _signInWithGoogleDrive,
                child: const Text('Sign in'),
              ),
            )
          else ...[
            SwitchListTile(
              title: const Text('Automatic Google Drive sync & backup'),
              subtitle: Text(
                'Auto-syncs custom songs, playlists, and favourites after edits · ${_formatBackupTime(settings.lastDriveBackupTimestamp)}',
              ),
              value: settings.syncBackupAutomatically,
              onChanged: (v) => unawaited(
                ref
                    .read(libraryControllerProvider.notifier)
                    .updateSettings(
                      settings.copyWith(syncBackupAutomatically: v),
                    ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Sync with Google Drive now'),
              subtitle: Text(
                'Two-way per-song merge with Songbook/songbook-backup-v2.json · ${_formatBackupTime(settings.lastDriveBackupTimestamp)}',
              ),
              onTap: _busy ? null : _backupToDrive,
            ),
            ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('Restore & merge from Google Drive'),
              onTap: _busy ? null : _restoreFromDrive,
            ),
            ListTile(
              leading: const Icon(Icons.edit_document),
              title: const Text('Browse & edit Drive songs'),
              subtitle: const Text(
                'Open .txt / .cho files from Songbook/ and save in-place',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(showDriveSongsSheet(context, ref)),
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Disconnect Google Drive'),
              onTap: () async {
                await driveClient.signOut();
                if (mounted) setState(() => _driveSignedIn = false);
              },
            ),
          ],
        ],
        const Divider(),
        const _SectionLabel('Privacy & Data'),
        ListTile(
          leading: Icon(Icons.delete_forever_outlined, color: colorScheme.error),
          title: Text(
            'Delete my server data',
            style: TextStyle(color: colorScheme.error),
          ),
          subtitle: const Text(
            'Remove anonymous account, shares, and feedback threads from songbook.igrek.dev',
          ),
          onTap: _deleteServerAccount,
        ),
      ],
    );
  }
}

class _AboutHelpSettingsBody extends ConsumerWidget {
  const _AboutHelpSettingsBody();

  Future<void> _openSecretCommandsDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => const _SecretCommandsDialog(),
    );
    if (!context.mounted) return;
    if (action == 'admin') {
      unawaited(context.push(AppRoutes.admin));
    } else if (action == 'logs') {
      await showDialog<void>(
        context: context,
        builder: (_) => const _AppLogsDialog(),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final isAdmin = ref.watch(adminAuthProvider.select((s) => s.isSignedIn));

    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.school_outlined),
          title: const Text('Chord format guide'),
          subtitle: const Text(
            'Learn how inline chords and guitar tabs work across screen sizes',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(context.push(AppRoutes.editorTutorial)),
        ),
        ListTile(
          leading: const Icon(Icons.keyboard_outlined),
          title: const Text('Keyboard shortcuts'),
          subtitle: const Text('Desktop, Web, and Android TV key bindings (?)'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(showKeyboardShortcutsDialog(context)),
        ),
        ListTile(
          leading: const Icon(Icons.forum_outlined),
          title: const Text('Feedback & Proposals'),
          subtitle: const Text('Report issues, request songs, or track submissions'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(context.push(AppRoutes.feedback)),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('Songbook v2.0.0'),
          subtitle: Text(
            'Catalog v${library.syncState.catalogVersion} · rev ${library.syncState.lastRevision} · ${library.publicSongs.length} songs',
          ),
        ),
        ListTile(
          leading: const Icon(Icons.history_edu_outlined),
          title: const Text('Changelog'),
          subtitle: const Text('View release notes and version history'),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => unawaited(
            ref
                .read(platformBridgeProvider)
                .openExternalUrl(
                  'https://igrek51.github.io/android-songbook/CHANGELOG/',
                ),
          ),
        ),
        const ListTile(
          leading: Icon(Icons.verified_outlined),
          title: Text('Free & Open-Source (GPL-3.0)'),
          subtitle: Text(
            'Zero ads, zero in-app purchases, zero analytics, and F-Droid ready.',
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.admin_panel_settings_outlined),
          title: Text(isAdmin ? 'Open Admin Panel' : 'Admin login'),
          subtitle: Text(
            isAdmin
                ? 'Signed in with scoped admin token'
                : 'Sign in with a scoped token to review proposals and feedback',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(context.push(AppRoutes.admin)),
        ),
        ListTile(
          leading: const Icon(Icons.terminal_outlined),
          title: const Text('Secret commands'),
          subtitle: const Text('Power-user diagnostics and quick commands'),
          onTap: () => unawaited(_openSecretCommandsDialog(context, ref)),
        ),
      ],
    );
  }
}

class _SecretCommandsDialog extends ConsumerStatefulWidget {
  const _SecretCommandsDialog();

  @override
  ConsumerState<_SecretCommandsDialog> createState() =>
      _SecretCommandsDialogState();
}

class _SecretCommandsDialogState extends ConsumerState<_SecretCommandsDialog> {
  final TextEditingController _cmdCtrl = TextEditingController();
  final SecretCommander _commander = SecretCommander();
  String _output = 'Type "help" to see available commands.';
  bool _isError = false;
  bool _running = false;

  @override
  void dispose() {
    _cmdCtrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final cmd = _cmdCtrl.text;
    setState(() => _running = true);
    final res = await _commander.execute(ref, cmd);
    if (!mounted) return;
    _cmdCtrl.clear();
    if (res.openAdminPanel) {
      Navigator.of(context).pop('admin');
      return;
    }
    if (res.openLogsViewer) {
      Navigator.of(context).pop('logs');
      return;
    }
    setState(() {
      _output = res.message;
      _isError = res.isError;
      _running = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Secret Commands'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              constraints: const BoxConstraints(maxHeight: 200),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _output,
                  style: TextStyle(
                    fontFamily: 'RobotoMono',
                    fontSize: 12,
                    color: _isError
                        ? colorScheme.error
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _cmdCtrl,
              autofocus: true,
              enabled: !_running,
              decoration: const InputDecoration(
                labelText: 'Command',
                hintText: 'help, udid, login <token>, moo...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) => unawaited(_run()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _running ? null : _run,
          child: const Text('Run'),
        ),
      ],
    );
  }
}

class _AppLogsDialog extends StatefulWidget {
  const _AppLogsDialog();

  @override
  State<_AppLogsDialog> createState() => _AppLogsDialogState();
}

class _AppLogsDialogState extends State<_AppLogsDialog> {
  @override
  Widget build(BuildContext context) {
    final dump = AppLogBuffer.instance.dumpReversed();
    return AlertDialog(
      title: const Text('Session Logs'),
      content: SizedBox(
        width: 500,
        height: 320,
        child: SingleChildScrollView(
          child: SelectableText(
            dump,
            style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 12),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            AppLogBuffer.instance.clear();
            setState(() {});
          },
          child: const Text('Clear'),
        ),
        TextButton.icon(
          onPressed: () {
            unawaited(Clipboard.setData(ClipboardData(text: dump)));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Logs copied to clipboard')),
            );
          },
          icon: const Icon(Icons.copy, size: 16),
          label: const Text('Copy'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _SimpleTextDialog extends StatefulWidget {
  const _SimpleTextDialog({
    required this.title,
    required this.label,
    required this.confirmLabel,
    this.initialValue = '',
  });

  final String title;
  final String label;
  final String confirmLabel;
  final String initialValue;

  @override
  State<_SimpleTextDialog> createState() => _SimpleTextDialogState();
}

class _SimpleTextDialogState extends State<_SimpleTextDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _ImportBackupDialog extends StatefulWidget {
  const _ImportBackupDialog({
    required this.title,
    required this.hintText,
  });

  final String title;
  final String hintText;

  @override
  State<_ImportBackupDialog> createState() => _ImportBackupDialogState();
}

class _ImportBackupDialogState extends State<_ImportBackupDialog> {
  final TextEditingController _ctrl = TextEditingController();
  bool _merge = true;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _ctrl,
              maxLines: 8,
              autofocus: true,
              decoration: InputDecoration(
                hintText: widget.hintText,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Merge with existing data'),
              subtitle: const Text(
                'Keep current songs/playlists and merge incoming items',
              ),
              value: _merge,
              onChanged: (v) => setState(() => _merge = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop((raw: _ctrl.text, merge: _merge)),
          child: const Text('Import'),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

String _fontLabel(FontFamilyPreference pref) {
  return switch (pref) {
    FontFamilyPreference.sans => 'Roboto (Sans)',
    FontFamilyPreference.serif => 'Noto Serif',
    FontFamilyPreference.monospace => 'Roboto Mono',
  };
}

String _mediaBehaviourLabel(MediaButtonBehaviour b) {
  return switch (b) {
    MediaButtonBehaviour.scrollDownNextSong => 'Scroll & next song',
    MediaButtonBehaviour.scrollDown => 'Scroll down',
    MediaButtonBehaviour.nextSong => 'Next song',
    MediaButtonBehaviour.doNothing => 'Do nothing',
  };
}

String _homeScreenLabel(HomeScreenPreference pref) {
  return switch (pref) {
    HomeScreenPreference.topSongs => 'Top Songs',
    HomeScreenPreference.songTree => 'Artists',
    HomeScreenPreference.songSearch => 'Search',
    HomeScreenPreference.latestSongs => 'Latest',
    HomeScreenPreference.playlists => 'Playlists',
    HomeScreenPreference.customSongs => 'My Songs',
    HomeScreenPreference.favourites => 'Favourites',
    HomeScreenPreference.history => 'History',
    HomeScreenPreference.lastSong => 'Last opened song',
  };
}
