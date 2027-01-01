import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/error_feedback.dart';
import '../../app/keyboard_shortcuts_dialog.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_providers.dart';
import '../../core/models/models.dart';
import '../../core/storage/device_identity_service.dart';
import '../../core/storage/migration/legacy_backup_codec.dart';
import '../../core/storage/migration/legacy_v1_auto_migrator.dart';
import '../../core/storage/migration/legacy_v1_migrator.dart';
import '../../core/storage/storage_providers.dart';
import '../../l10n/app_strings.dart';
import '../../platform/client_info.dart';
import '../../platform/drive_oauth_helper.dart';
import '../../platform/platform_bridge.dart';
import '../account/account_service.dart';
import '../cast/cast_service.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';
import '../preview/chord_diagrams_screen.dart';
import '../preview/preview_panels.dart';
import '../secret/secret_commands_dialog.dart';
import '../shares/share_screens.dart';
import 'app_rating_sheet.dart';
import 'backup_service.dart';
import 'install_web_app_dialog.dart';

enum _SettingsCategory {
  display(
    title: 'Display',
    subtitle: 'Theme, pure black, fonts, chords layout, top bar shortcuts',
    icon: Icons.palette_outlined,
  ),
  chords(
    title: 'Chords',
    subtitle: 'Chord notation, sharp notes, instrument, diagram orientation',
    icon: Icons.music_note_outlined,
  ),
  autoscroll(
    title: 'Controls',
    subtitle: 'Scroll speed, auto-start, eye guide, volume & media keys',
    icon: Icons.speed_outlined,
  ),
  catalog(
    title: 'Catalog',
    subtitle: 'Language filter, lyrics search, catalog sync, random pool',
    icon: Icons.translate_outlined,
  ),
  backup(
    title: 'Sync & Data',
    subtitle: 'Nickname, Cloud Sync & Backup, JSON & v1 .bak backups, folder sync',
    icon: Icons.cloud_sync_outlined,
  ),
  about(
    title: 'About',
    subtitle: 'Chord format guide, FOSS license, admin login, diagnostics commands',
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
    required this.keyId,
    required this.title,
    required this.titlePl,
    required this.subtitle,
    required this.subtitlePl,
    required this.keywords,
    required this.category,
  });

  final String keyId;
  final String title;
  final String titlePl;
  final String subtitle;
  final String subtitlePl;
  final String keywords;
  final _SettingsCategory category;
}

const List<_SearchableSettingEntry> _searchableEntries = [
  _SearchableSettingEntry(
    keyId: 'app_language',
    title: 'App language',
    titlePl: 'Język aplikacji',
    subtitle: 'Switch interface between English, Polish, or System default',
    subtitlePl: 'Zmień język interfejsu: angielski, polski lub systemowy',
    keywords: 'app language locale interface english polish język aplikacji polski angielski',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'theme',
    title: 'Theme (Dark Side of the Moon / Whiter Shade of Pale)',
    titlePl: 'Motyw (Dark Side of the Moon / Whiter Shade of Pale)',
    subtitle: 'Choose app color theme',
    subtitlePl: 'Wybierz motyw kolorystyczny aplikacji',
    keywords:
        'theme dark light system side moon whiter shade pale color scheme motyw ciemny jasny wygląd',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'pure_black',
    title: 'Pure black (AMOLED)',
    titlePl: 'Czysta czerń (AMOLED)',
    subtitle: 'Use true black surfaces in dark mode',
    subtitlePl: 'Użyj czystej czerni w trybie ciemnym',
    keywords: 'amoled oled black dark czerń czarny',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'font',
    title: 'Font family & size',
    titlePl: 'Czcionka i rozmiar',
    subtitle: 'Adjust lyrics and editor typography',
    subtitlePl: 'Dostosuj czcionkę tekstu i edytora',
    keywords: 'font size roboto serif monospace text czcionka rozmiar',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'chords_display_style',
    title: 'Chords display style',
    titlePl: 'Styl wyświetlania akordów',
    subtitle: 'Chords above, inline, aligned right, chords/lyrics only',
    subtitlePl: 'Akordy nad tekstem, w linii, po prawej, tylko akordy/tekst',
    keywords: 'inline above right lyrics only chords display style chwyty akordy styl',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'horizontal_scroll',
    title: 'Horizontal scroll',
    titlePl: 'Przewijanie poziome',
    subtitle: 'Keep long lyric lines unwrapped instead of wrapping',
    subtitlePl: 'Nie zawijaj długich wersów, przewijaj poziomo',
    keywords: 'horizontal scroll wrap lines long lyrics przewijanie poziome zawijanie wersy',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'keep_screen_on',
    title: 'Keep screen on',
    titlePl: 'Nie wygaszaj ekranu',
    subtitle: 'Prevent screen sleep while reading songs',
    subtitlePl: 'Zapobiegaj wygaszaniu ekranu podczas czytania',
    keywords: 'wake lock screen sleep stay awake ekran wygaszanie',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'trim_whitespaces',
    title: 'Trim extra whitespace',
    titlePl: 'Przycinaj zbędne spacje',
    subtitle: 'Clean up trailing spaces and tabs when rendering lyrics',
    subtitlePl: 'Usuwaj końcowe spacje i tabulatory podczas wyświetlania tekstu',
    keywords: 'trim whitespace spaces tabs formatting spacje tabulatory przycinaj',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'start_screen',
    title: 'Start screen',
    titlePl: 'Ekran startowy',
    subtitle: 'Choose which screen opens when launching Songbook',
    subtitlePl: 'Wybierz ekran otwierany po uruchomieniu aplikacji',
    keywords: 'start home initial launch screen tab ekran startowy domyślny',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'top_bar_shortcuts',
    title: 'Preview top bar shortcuts',
    titlePl: 'Skróty górnego paska podglądu',
    subtitle: 'Choose which shortcuts appear in the song preview toolbar',
    subtitlePl: 'Wybierz skróty wyświetlane na pasku podglądu piosenki',
    keywords: 'toolbar top bar buttons random transpose autoscroll playlists pasek skróty',
    category: _SettingsCategory.display,
  ),
  _SearchableSettingEntry(
    keyId: 'chord_notation',
    title: 'Chord notation',
    titlePl: 'Notacja akordów',
    subtitle: 'English (B, F#), German (H, F#), German (H, Fis), Dutch (B, Fis), Solfege, Japanese',
    subtitlePl: 'Angielska (B, F#), niemiecka (H, F#), niemiecka (H, Fis), holenderska (B, Fis), solmizacyjna, japońska',
    keywords: 'notation german english dutch solfege japanese h b fis notacja niemiecka angielska holenderska',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    keyId: 'force_sharps',
    title: 'Force sharp notes',
    titlePl: 'Wymuszaj krzyżyki (#)',
    subtitle: 'Prefer F# and C# over Gb and Db',
    subtitlePl: 'Pokazuj F# i C# zamiast Gb i Db',
    keywords: 'sharps flats accidental krzyżyki bemole',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    keyId: 'instrument',
    title: 'Instrument',
    titlePl: 'Instrument',
    subtitle: 'Guitar, ukulele, mandolin, or piano',
    subtitlePl: 'Gitara, ukulele, mandolina lub pianino',
    keywords: 'guitar ukulele mandolin piano instrument gitara pianino',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    keyId: 'chord_diagram_orientation',
    title: 'Chord diagram orientation',
    titlePl: 'Orientacja diagramów akordów',
    subtitle: 'Horizontal or vertical fretboard in diagrams and detector',
    subtitlePl: 'Poziomy lub pionowy gryf w diagramach i rozpoznawaniu akordów',
    keywords: 'chord diagram detector orientation horizontal vertical fretboard diagramy wykrywacz rozpoznaj akordy orientacja pozioma pionowa',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    keyId: 'play_chord_on_tap',
    title: 'Play chord on tap',
    titlePl: 'Odtwarzaj akord po kliknięciu',
    subtitle: 'Strum tapped chords on acoustic guitar in Song Preview and Editor',
    subtitlePl: 'Odtwarzaj kliknięte akordy na gitarze w podglądzie piosenki i edytorze',
    keywords: 'play chord sound audio guitar tap click strum dźwięk chwyt akord gitara kliknięcie',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    keyId: 'open_chord_diagram_on_tap',
    title: 'Open chord diagrams on tap',
    titlePl: 'Otwieraj diagramy akordów po kliknięciu',
    subtitle: 'Show the chord diagram sheet when tapping a chord in Song Preview',
    subtitlePl: 'Pokaż diagramy akordów po kliknięciu akordu w podglądzie piosenki',
    keywords: 'open chord diagram tap click sheet fingering diagramy chwytów akordów kliknięcie',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    keyId: 'restore_transposition',
    title: 'Restore transposition per song',
    titlePl: 'Zapamiętuj transpozycję piosenek',
    subtitle: 'Remember your transpose offset and capo for each song',
    subtitlePl: 'Zapamiętaj wybraną transpozycję i kapodaster dla każdej piosenki',
    keywords: 'restore remember transposition transpose offset key capo transpozycja kapodaster zapamiętuj',
    category: _SettingsCategory.chords,
  ),
  _SearchableSettingEntry(
    keyId: 'autoscroll_speed',
    title: 'Autoscroll speed & behavior',
    titlePl: 'Prędkość i zachowanie autoprzewijania',
    subtitle: 'Default speed, per-song speed, auto-start, eye guide',
    subtitlePl: 'Domyślna prędkość, na piosenkę, autostart, linia wzroku',
    keywords: 'scroll speed autoscroll eye focus auto advance przewijanie prędkość',
    category: _SettingsCategory.autoscroll,
  ),
  _SearchableSettingEntry(
    keyId: 'autoscroll_double_tap',
    title: 'Double-tap to start autoscroll',
    titlePl: 'Dwukrotne dotknięcie uruchamia przewijanie',
    subtitle: 'Double-tap anywhere on lyrics to start scrolling (single tap stops it)',
    subtitlePl: 'Dwukrotnie dotknij tekstu, aby uruchomić przewijanie (pojedyncze zatrzymuje)',
    keywords: 'double tap autoscroll start gesture dwukrotne dotknięcie autoprzewijanie gest',
    category: _SettingsCategory.autoscroll,
  ),
  _SearchableSettingEntry(
    keyId: 'hardware_controls',
    title: 'Volume keys & headset button',
    titlePl: 'Przyciski głośności i słuchawek',
    subtitle: 'Control scrolling and next song with hardware keys',
    subtitlePl: 'Steruj przewijaniem i następną piosenką klawiszami',
    keywords: 'volume media button headphones remote głośność słuchawki klawisze',
    category: _SettingsCategory.autoscroll,
  ),
  _SearchableSettingEntry(
    keyId: 'language_filter',
    title: 'Language filter & catalog sync',
    titlePl: 'Filtr języków i synchronizacja katalogu',
    subtitle: 'Hide languages, sync official songs, full-text lyrics search',
    subtitlePl: 'Ukryj języki, synchronizuj katalog, szukaj w tekście',
    keywords: 'language polish english sync catalog search lyrics random język katalog',
    category: _SettingsCategory.catalog,
  ),
  _SearchableSettingEntry(
    keyId: 'refresh_catalog_startup',
    title: 'Refresh catalog on startup',
    titlePl: 'Odświeżaj katalog przy starcie',
    subtitle: 'Automatically check for catalog updates when opening Songbook',
    subtitlePl: 'Automatycznie sprawdzaj aktualizacje katalogu po uruchomieniu',
    keywords: 'refresh catalog startup sync auto update launch katalog start odświeżaj synchronizacja',
    category: _SettingsCategory.catalog,
  ),
  _SearchableSettingEntry(
    keyId: 'api_server_url',
    title: 'API server URL',
    titlePl: 'Adres serwera API',
    subtitle: 'Use the default Songbook server or a self-hosted API URL',
    subtitlePl: 'Użyj domyślnego serwera Songbook lub własnego adresu API',
    keywords: 'api server url self hosted backend endpoint host custom serwer adres własny katalog',
    category: _SettingsCategory.catalog,
  ),
  _SearchableSettingEntry(
    keyId: 'account_nickname',
    title: 'Account nickname & device ID',
    titlePl: 'Nick konta i ID urządzenia',
    subtitle: 'Manage anonymous device account or delete server data',
    subtitlePl: 'Zarządzaj anonimowym kontem lub usuń dane z serwera',
    keywords: 'account nickname profile gdpr delete server data konto nick usuń',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    keyId: 'cloud_backup',
    title: 'Cloud Sync & Backup (Google Drive)',
    titlePl: 'Synchronizacja i kopia w chmurze (Dysk Google)',
    subtitle:
        'Sync custom songs after edits and automatically sync settings, playlists, and favorites',
    subtitlePl:
        'Synchronizuj własne piosenki po zmianach oraz ustawienia, playlisty i ulubione',
    keywords:
        'cloud sync backup google drive auto automatic startup 24h songbook folder crosstrack custom songs settings kopia chmura dysk synchronizacja start uruchomieniu',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    keyId: 'shared_resources',
    title: 'Shared resources',
    titlePl: 'Udostępnione zasoby',
    subtitle: 'View and revoke public Google Drive share links',
    subtitlePl: 'Przeglądaj i cofaj publiczne linki udostępniania z Dysku Google',
    keywords:
        'shared resources links revoke remove public google drive playlist song udostępnione zasoby linki cofnij usuń',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    keyId: 'portable_backup',
    title: 'Portable JSON & v1 .bak backup',
    titlePl: 'Kopia zapasowa JSON i v1 .bak',
    subtitle: 'Export, merge, restore backups, or import Android v1 .bak',
    subtitlePl: 'Eksportuj, łącz, przywracaj kopie lub importuj plik v1 .bak',
    keywords: 'backup export import restore migration bak json drive kopia dysk',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    keyId: 'editor_version_history',
    title: 'Keep editor version history',
    titlePl: 'Zachowuj historię wersji w edytorze',
    subtitle: 'Save up to 10 automatic local rollback snapshots whenever you edit a custom song',
    subtitlePl: 'Zapisuj automatycznie do 10 lokalnych kopii wersji przy każdej edycji własnej piosenki',
    keywords: 'history snapshots rollback version editor custom songs historia wersji migawki edytor',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    keyId: 'editor_autosave_drafts',
    title: 'Autosave editor drafts',
    titlePl: 'Autozapis szkiców w edytorze',
    subtitle: 'Save unsaved editor changes locally so they can be recovered if the app closes in the background',
    subtitlePl: 'Zapisuj lokalnie niezapisane zmiany w edytorze, aby można je było odzyskać po zamknięciu aplikacji w tle',
    keywords: 'autosave draft recover unsaved editor backup autozapis szkic robocza niezapisane edytor',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    keyId: 'local_folder_backup',
    title: 'Local folder backup',
    titlePl: 'Automatyczna kopia w folderze lokalnym',
    subtitle: 'Save automatic rolling backups to a local device folder',
    subtitlePl: 'Zapisuj automatyczne kopie zapasowe w wybranym folderze na urządzeniu',
    keywords: 'local folder saf syncthing auto backup directory folder lokalny kopia automatyczna',
    category: _SettingsCategory.backup,
  ),
  _SearchableSettingEntry(
    keyId: 'rate_app',
    title: 'Rate the app',
    titlePl: 'Oceń aplikację',
    subtitle: 'Support Songbook with a 5-star review on Google Play',
    subtitlePl: 'Wesprzyj Songbooka 5-gwiazdkową oceną w Google Play',
    keywords: 'rate review stars google play 5 star support oceń opinia gwiazdki',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    keyId: 'user_manual',
    title: 'User Manual (Online Docs)',
    titlePl: 'Podręcznik użytkownika (Dokumentacja)',
    subtitle: 'Full Songbook documentation and guides',
    subtitlePl: 'Pełna dokumentacja i poradniki Songbooka',
    keywords: 'manual docs documentation guide help handbook podręcznik dokumentacja pomoc',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    keyId: 'chord_format_guide',
    title: 'Chord format guide',
    titlePl: 'Poradnik formatowania akordów',
    subtitle: 'Learn how to format inline chords and tabs',
    subtitlePl: 'Zobacz jak poprawnie zapisywać akordy w tekście i tabulatury',
    keywords: 'tutorial guide format help poradnik pomoc',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    keyId: 'keyboard_shortcuts',
    title: 'Keyboard shortcuts',
    titlePl: 'Skróty klawiszowe',
    subtitle: 'Desktop, Web, and Android TV key bindings',
    subtitlePl: 'Skróty klawiszowe na komputer, przeglądarkę i Android TV',
    keywords: 'keyboard shortcuts hotkeys keybindings tv desktop skróty klawiszowe klawiatura',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    keyId: 'install_web_app',
    title: 'Install as a Web App',
    titlePl: 'Zainstaluj jako aplikację webową',
    subtitle: 'Add Songbook to your home screen or desktop',
    subtitlePl: 'Dodaj Songbooka do ekranu głównego lub pulpitu',
    keywords: 'install pwa web app home screen shortcut firefox chrome safari zainstaluj skrót',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    keyId: 'songbook_website',
    title: 'Songbook website',
    titlePl: 'Strona główna Songbooka',
    subtitle: 'Landing page, downloads & web app (songbook.igrek.dev)',
    subtitlePl: 'Strona główna, pobieranie i aplikacja webowa (songbook.igrek.dev)',
    keywords: 'website homepage landing page web app download songbook.igrek.dev strona główna internetowa',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    keyId: 'author_info',
    title: 'Author: Ireneusz Szulc',
    titlePl: 'Autor: Ireneusz Szulc',
    subtitle: 'GitHub profile (github.com/igrek51)',
    subtitlePl: 'Profil GitHub (github.com/igrek51)',
    keywords: 'author autor ireneusz szulc github igrek51 developer creator',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    keyId: 'source_code',
    title: 'Source code (Free & Open-Source)',
    titlePl: 'Kod źródłowy (Darmowy i otwarty)',
    subtitle: 'Songbook project on GitHub (github.com/igrek51/songbook)',
    subtitlePl: 'Projekt Songbook na GitHub (github.com/igrek51/songbook)',
    keywords: 'source code github repo repository songbook open source foss gpl kod źródłowy',
    category: _SettingsCategory.about,
  ),
  _SearchableSettingEntry(
    keyId: 'admin_secret',
    title: 'Diagnostics commands',
    titlePl: 'Komendy diagnostyczne',
    subtitle: 'Run diagnostics and quick commands',
    subtitlePl: 'Uruchom komendy diagnostyczne i szybkie polecenia',
    keywords: 'diagnostics secret commands console udid reset komendy logi',
    category: _SettingsCategory.about,
  ),
];

/// Overridable flag indicating whether the current runtime is Web (used to show
/// web-only actions like "Install as a Web App" in Settings > About).
final isWebRuntimeProvider = Provider<bool>((ref) => kIsWeb);

/// Overridable browser/platform target for PWA install instructions.
final webInstallTargetProvider = Provider<WebInstallTarget>(
  (ref) => detectCurrentWebInstallTarget(),
);

/// Searchable 6-category hierarchical Settings home screen.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.initialCategory,
    this.initialHighlightKey,
  });

  final String? initialCategory;
  final String? initialHighlightKey;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  _SettingsCategory _selectedCategory = _SettingsCategory.display;
  String? _highlightKey;
  int _highlightNonce = 0;

  _SettingsCategory? _parseCategory(String? raw) {
    final requested = raw?.trim();
    if (requested == null || requested.isEmpty) return null;
    for (final cat in _SettingsCategory.values) {
      if (cat.name == requested) return cat;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final parsed = _parseCategory(widget.initialCategory);
    if (parsed != null) {
      _selectedCategory = parsed;
    }
    _highlightKey = widget.initialHighlightKey;
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCategory != oldWidget.initialCategory) {
      final parsed = _parseCategory(widget.initialCategory);
      if (parsed != null) {
        _selectedCategory = parsed;
      }
    }
    if (widget.initialHighlightKey != oldWidget.initialHighlightKey) {
      _highlightKey = widget.initialHighlightKey;
      if (_highlightKey != null) {
        _highlightNonce++;
      }
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _categoryUrl(_SettingsCategory category, {String? highlightKey}) {
    return Uri(
      path: AppRoutes.settings,
      queryParameters: <String, String>{
        'category': category.name,
        if (highlightKey != null && highlightKey.isNotEmpty)
          'highlight': highlightKey,
      },
    ).toString();
  }

  void _openCategory(
    _SettingsCategory category, {
    required bool isWide,
    String? highlightKey,
  }) {
    final router = GoRouter.maybeOf(context);
    final targetUrl = _categoryUrl(category, highlightKey: highlightKey);
    if (isWide) {
      setState(() {
        _selectedCategory = category;
        _highlightKey = highlightKey;
        if (highlightKey != null) {
          _highlightNonce++;
        }
      });
      if (router != null) {
        final currentUri = currentRouterUri(router);
        if (currentUri.path == AppRoutes.settings &&
            currentUri.toString() != targetUrl) {
          router.replace<void>(targetUrl);
        }
      }
      return;
    }
    if (router != null) {
      unawaited(router.push<void>(targetUrl));
      return;
    }
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => _SettingsCategoryPage(
            category: category,
            highlightKey: highlightKey,
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryBody(
    _SettingsCategory category, {
    String? highlightKey,
    int highlightNonce = 0,
  }) {
    return switch (category) {
      _SettingsCategory.display => _DisplaySettingsBody(
        highlightKey: highlightKey,
        highlightNonce: highlightNonce,
      ),
      _SettingsCategory.chords => _ChordsSettingsBody(
        highlightKey: highlightKey,
        highlightNonce: highlightNonce,
      ),
      _SettingsCategory.autoscroll => _AutoscrollSettingsBody(
        highlightKey: highlightKey,
        highlightNonce: highlightNonce,
      ),
      _SettingsCategory.catalog => _CatalogSettingsBody(
        highlightKey: highlightKey,
        highlightNonce: highlightNonce,
      ),
      _SettingsCategory.backup => _BackupAccountSettingsBody(
        highlightKey: highlightKey,
        highlightNonce: highlightNonce,
      ),
      _SettingsCategory.about => _AboutHelpSettingsBody(
        highlightKey: highlightKey,
        highlightNonce: highlightNonce,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    if (!isWide &&
        widget.initialCategory != null &&
        widget.initialCategory!.trim().isNotEmpty) {
      return _SettingsCategoryPage(
        category: _selectedCategory,
        highlightKey: _highlightKey,
      );
    }
    final trimmed = _query.trim().toLowerCase();
    final inAppReviewSupported =
        ref.watch(inAppReviewSupportedProvider).value ?? false;
    final isWebRuntime = ref.watch(isWebRuntimeProvider);
    final matches = trimmed.isEmpty
        ? const <_SearchableSettingEntry>[]
        : _searchableEntries
              .where(
                (e) =>
                    (e.keyId != 'rate_app' || inAppReviewSupported) &&
                    (e.keyId != 'install_web_app' || isWebRuntime) &&
                    (e.title.toLowerCase().contains(trimmed) ||
                        e.titlePl.toLowerCase().contains(trimmed) ||
                        e.subtitle.toLowerCase().contains(trimmed) ||
                        e.subtitlePl.toLowerCase().contains(trimmed) ||
                        e.keywords.contains(trimmed) ||
                        e.category.title.toLowerCase().contains(trimmed) ||
                        s.categoryTitle(e.category.name).toLowerCase().contains(
                          trimmed,
                        )),
              )
              .toList(growable: false);

    final masterPane = Column(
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
                      tooltip: s.t('Clear search', 'Wyczyść wyszukiwanie'),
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
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            s.t(
                              'No settings matching "$_query"',
                              'Brak ustawień pasujących do "$_query"',
                            ),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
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
                            title: Text(s.t(item.title, item.titlePl)),
                            subtitle: Text(
                              '${s.categoryTitle(item.category.name)} · ${s.t(item.subtitle, item.subtitlePl)}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openCategory(
                              item.category,
                              isWide: isWide,
                              highlightKey: item.keyId,
                            ),
                          );
                        },
                      ))
              : ListView.separated(
                  itemCount: _SettingsCategory.values.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, idx) {
                    final cat = _SettingsCategory.values[idx];
                    final isSelected = isWide && _selectedCategory == cat;
                    return ListTile(
                      selected: isSelected,
                      selectedTileColor: colorScheme.secondaryContainer
                          .withValues(alpha: 0.45),
                      leading: CircleAvatar(
                        backgroundColor: colorScheme.secondaryContainer,
                        foregroundColor: colorScheme.onSecondaryContainer,
                        child: Icon(cat.icon, size: 20),
                      ),
                      title: Text(s.categoryTitle(cat.name)),
                      subtitle: Text(s.categorySubtitle(cat.name)),
                      trailing: isWide ? null : const Icon(Icons.chevron_right),
                      onTap: () => _openCategory(cat, isWide: isWide),
                    );
                  },
                ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.settingsTitle),
      ),
      body: isWide
          ? Row(
              children: [
                SizedBox(width: 340, child: masterPane),
                const VerticalDivider(width: 1, thickness: 1),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Material(
                        color: colorScheme.surfaceContainerLow,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _selectedCategory.icon,
                                size: 20,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                s.categoryTitle(_selectedCategory.name),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: _buildCategoryBody(
                          _selectedCategory,
                          highlightKey: _highlightKey,
                          highlightNonce: _highlightNonce,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : masterPane,
    );
  }
}

class _SettingsCategoryPage extends ConsumerWidget {
  const _SettingsCategoryPage({
    required this.category,
    this.highlightKey,
  });

  final _SettingsCategory category;
  final String? highlightKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: (GoRouter.maybeOf(context)?.canPop() ??
                Navigator.of(context).canPop())
            ? null
            : IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.go(AppRoutes.settings),
              ),
        title: Text(s.categoryTitle(category.name))),
      body: switch (category) {
        _SettingsCategory.display => _DisplaySettingsBody(
          highlightKey: highlightKey,
        ),
        _SettingsCategory.chords => _ChordsSettingsBody(
          highlightKey: highlightKey,
        ),
        _SettingsCategory.autoscroll => _AutoscrollSettingsBody(
          highlightKey: highlightKey,
        ),
        _SettingsCategory.catalog => _CatalogSettingsBody(
          highlightKey: highlightKey,
        ),
        _SettingsCategory.backup => _BackupAccountSettingsBody(
          highlightKey: highlightKey,
        ),
        _SettingsCategory.about => _AboutHelpSettingsBody(
          highlightKey: highlightKey,
        ),
      },
    );
  }
}

class _HighlightableSetting extends StatefulWidget {
  const _HighlightableSetting({
    required this.id,
    required this.highlightKey,
    this.highlightNonce = 0,
    required this.child,
  });

  final String id;
  final String? highlightKey;
  final int highlightNonce;
  final Widget child;

  @override
  State<_HighlightableSetting> createState() => _HighlightableSettingState();
}

class _HighlightableSettingState extends State<_HighlightableSetting> {
  bool _highlighted = false;
  Timer? _fadeTimer;

  @override
  void initState() {
    super.initState();
    if (widget.highlightKey == widget.id) {
      _triggerHighlight();
    }
  }

  @override
  void didUpdateWidget(covariant _HighlightableSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlightKey == widget.id &&
        (oldWidget.highlightKey != widget.highlightKey ||
            oldWidget.highlightNonce != widget.highlightNonce)) {
      _triggerHighlight();
    }
  }

  void _triggerHighlight() {
    _fadeTimer?.cancel();
    setState(() => _highlighted = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 280),
          alignment: 0.25,
        ),
      );
    });
    _fadeTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _highlighted = false);
      }
    });
  }

  @override
  void dispose() {
    _fadeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tint = Theme.of(
      context,
    ).colorScheme.primaryContainer.withValues(alpha: 0.35);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(
        end: _highlighted ? tint : Colors.transparent,
      ),
      duration: const Duration(milliseconds: 350),
      builder: (context, color, child) => Material(
        type: color == null || color.a == 0
            ? MaterialType.transparency
            : MaterialType.canvas,
        color: color == null || color.a == 0 ? null : color,
        child: child,
      ),
      child: widget.child,
    );
  }
}

Future<T?> _showOptionPickerSheet<T>({
  required BuildContext context,
  required String title,
  required List<T> options,
  required T selected,
  required String Function(T) labelBuilder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Text(
                  title,
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final option in options)
                      ListTile(
                        leading: Icon(
                          option == selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: option == selected
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        title: Text(labelBuilder(option)),
                        selected: option == selected,
                        onTap: () => Navigator.of(sheetContext).pop(option),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _DisplaySettingsBody extends ConsumerWidget {
  const _DisplaySettingsBody({this.highlightKey, this.highlightNonce = 0});

  final String? highlightKey;
  final int highlightNonce;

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

    Widget wrap(String id, Widget child) => _HighlightableSetting(
      id: id,
      highlightKey: highlightKey,
      highlightNonce: highlightNonce,
      child: child,
    );

    final s = AppStrings.of(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _SectionLabel(s.appearanceSection),
        wrap(
          'app_language',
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
        ),
        wrap(
          'theme',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: Text(s.themeLabel),
                subtitle: Text(s.themeSubtitle),
                dense: true,
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: ThemeSegmentedSelector(),
              ),
            ],
          ),
        ),
        wrap(
          'pure_black',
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
        ),
        const Divider(),
        _SectionLabel(s.typographySection),
        wrap(
          'font',
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(s.t('Lyrics font', 'Czcionka tekstu')),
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
                title: Text(s.t('Editor font', 'Czcionka edytora')),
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
                    Expanded(
                      child: Text(
                        s.t('Default font size', 'Domyślny rozmiar czcionki'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${settings.fontSize.round()} sp'),
                  ],
                ),
              ),
              Slider(
                value: settings.fontSize.clamp(8.0, 64.0),
                min: 8,
                max: 64,
                divisions: 56,
                onChanged: (v) => save(settings.copyWith(fontSize: v)),
              ),
            ],
          ),
        ),
        wrap(
          'chords_display_style',
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  s.t('Chords display style', 'Styl wyświetlania akordów'),
                ),
                trailing: DropdownButton<ChordsDisplayStyle>(
                  value: settings.chordsDisplayStyle,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final style in ChordsDisplayStyle.values)
                      DropdownMenuItem(
                        value: style,
                        child: Text(displayStyleLabel(style, s)),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      save(settings.copyWith(chordsDisplayStyle: v));
                    }
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: ChordsDisplayStylePreview(
                  displayStyle: settings.chordsDisplayStyle,
                  targetNotation: settings.chordsNotation,
                  fontFamily: settings.fontFamily,
                  fontSize: settings.fontSize,
                  forceSharps: settings.forceSharpNotes,
                ),
              ),
            ],
          ),
        ),
        wrap(
          'horizontal_scroll',
          SwitchListTile(
            title: Text(s.horizontalScrollLabel),
            subtitle: Text(s.horizontalScrollSubtitle),
            value: settings.horizontalScroll,
            onChanged: (v) => save(settings.copyWith(horizontalScroll: v)),
          ),
        ),
        wrap(
          'keep_screen_on',
          SwitchListTile(
            title: Text(s.keepScreenOnLabel),
            subtitle: Text(s.keepScreenOnSubtitle),
            value: settings.keepScreenOn,
            onChanged: (v) => save(settings.copyWith(keepScreenOn: v)),
          ),
        ),
        wrap(
          'trim_whitespaces',
          SwitchListTile(
            title: Text(s.trimWhitespacesLabel),
            subtitle: Text(s.trimWhitespacesSubtitle),
            value: settings.trimWhitespaces,
            onChanged: (v) => save(settings.copyWith(trimWhitespaces: v)),
          ),
        ),
        wrap(
          'start_screen',
          ListTile(
            title: Text(s.startScreenLabel),
            subtitle: Text(_homeScreenLabel(s, settings.homeScreen)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final picked = await _showOptionPickerSheet<HomeScreenPreference>(
                context: context,
                title: s.startScreenLabel,
                options: HomeScreenPreference.values,
                selected: settings.homeScreen,
                labelBuilder: (h) => _homeScreenLabel(s, h),
              );
              if (picked != null) {
                save(settings.copyWith(homeScreen: picked));
              }
            },
          ),
        ),
        const Divider(),
        wrap(
          'top_bar_shortcuts',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _SectionLabel(
                s.t(
                  'Preview Top Bar Shortcuts',
                  'Skróty górnego paska podglądu',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                  s.t(
                    'Choose any shortcuts to show in the preview toolbar. Deselect all to hide the toolbar.',
                    'Wybierz skróty wyświetlane na pasku podglądu. Odznaczenie wszystkich ukrywa pasek.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final action in PreviewTopBarAction.values)
                      FilterChip(
                        label: Text(previewActionLabel(action, s)),
                        selected: settings.previewTopBarActions.contains(
                          action,
                        ),
                        onSelected: (selected) {
                          final next = List<PreviewTopBarAction>.of(
                            settings.previewTopBarActions,
                          );
                          if (selected) {
                            if (!next.contains(action)) {
                              next.add(action);
                            }
                          } else {
                            next.remove(action);
                          }
                          save(settings.copyWith(previewTopBarActions: next));
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChordsSettingsBody extends ConsumerWidget {
  const _ChordsSettingsBody({this.highlightKey, this.highlightNonce = 0});

  final String? highlightKey;
  final int highlightNonce;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final settings = ref.watch(libraryControllerProvider).settings;
    void save(AppSettings next) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).updateSettings(next),
      );
    }

    Widget wrap(String id, Widget child) => _HighlightableSetting(
      id: id,
      highlightKey: highlightKey,
      highlightNonce: highlightNonce,
      child: child,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        wrap(
          'chord_notation',
          ListTile(
            title: Text(s.t('Chord notation', 'Notacja akordów')),
            subtitle: Text(chordsNotationLabel(settings.chordsNotation, s)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final picked = await _showOptionPickerSheet<ChordsNotation>(
                context: context,
                title: s.t('Chord notation', 'Notacja akordów'),
                options: ChordsNotation.values,
                selected: settings.chordsNotation,
                labelBuilder: (n) => chordsNotationLabel(n, s),
              );
              if (picked != null) {
                save(settings.copyWith(chordsNotation: picked));
              }
            },
          ),
        ),
        wrap(
          'force_sharps',
          SwitchListTile(
            title: Text(s.t('Force sharp notes', 'Wymuszaj krzyżyki (#)')),
            subtitle: Text(
              s.t(
                'Display F#, C# instead of Gb, Db when transposing',
                'Wyświetlaj F#, C# zamiast Gb, Db podczas transpozycji',
              ),
            ),
            value: settings.forceSharpNotes,
            onChanged: (v) => save(settings.copyWith(forceSharpNotes: v)),
          ),
        ),
        const Divider(),
        wrap(
          'instrument',
          ListTile(
            title: Text(s.t('Instrument', 'Instrument')),
            subtitle: Text(instrumentLabel(settings.chordsInstrument, s)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final picked = await _showOptionPickerSheet<ChordsInstrument>(
                context: context,
                title: s.t('Instrument', 'Instrument'),
                options: ChordsInstrument.values,
                selected: settings.chordsInstrument,
                labelBuilder: (inst) => instrumentLabel(inst, s),
              );
              if (picked != null) {
                save(settings.copyWith(chordsInstrument: picked));
              }
            },
          ),
        ),
        wrap(
          'chord_diagram_orientation',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                child: Text(
                  s.t(
                    'Chord diagram orientation',
                    'Orientacja diagramów akordów',
                  ),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                  s.t(
                    'Applies to chord diagrams and chord detector fretboard',
                    'Dotyczy diagramów akordów oraz gryfu w rozpoznawaniu akordów',
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SegmentedButton<ChordDiagramStyle>(
                  segments: [
                    ButtonSegment(
                      value: ChordDiagramStyle.horizontal,
                      icon: const Icon(Icons.stay_current_landscape_outlined),
                      label: Text(s.t('Horizontal', 'Pozioma')),
                    ),
                    ButtonSegment(
                      value: ChordDiagramStyle.vertical,
                      icon: const Icon(Icons.stay_current_portrait_outlined),
                      label: Text(s.t('Vertical', 'Pionowa')),
                    ),
                  ],
                  selected: {settings.chordDiagramStyle},
                  onSelectionChanged: (sel) =>
                      save(settings.copyWith(chordDiagramStyle: sel.first)),
                ),
              ),
            ],
          ),
        ),
        wrap(
          'play_chord_on_tap',
          SwitchListTile(
            title: Text(
              s.t('Play chord on tap', 'Odtwarzaj akord po kliknięciu'),
            ),
            subtitle: Text(
              s.t(
                'Strum tapped chords on acoustic guitar in Song Preview and Editor',
                'Odtwarzaj kliknięte akordy na gitarze w podglądzie piosenki i edytorze',
              ),
            ),
            value: settings.playChordOnTap,
            onChanged: (v) => save(settings.copyWith(playChordOnTap: v)),
          ),
        ),
        wrap(
          'open_chord_diagram_on_tap',
          SwitchListTile(
            title: Text(
              s.t(
                'Open chord diagrams on tap',
                'Otwieraj diagramy akordów po kliknięciu',
              ),
            ),
            subtitle: Text(
              s.t(
                'Show the chord diagram sheet when tapping a chord in Song Preview',
                'Pokaż diagramy akordów po kliknięciu akordu w podglądzie piosenki',
              ),
            ),
            value: settings.openChordDiagramOnTap,
            onChanged: (v) =>
                save(settings.copyWith(openChordDiagramOnTap: v)),
          ),
        ),
        wrap(
          'restore_transposition',
          SwitchListTile(
            title: Text(
              s.t(
                'Restore transposition per song',
                'Zapamiętuj transpozycję piosenek',
              ),
            ),
            subtitle: Text(
              s.t(
                'Remember your transpose offset and capo for each song',
                'Zapamiętaj wybraną transpozycję i kapodaster dla każdej piosenki',
              ),
            ),
            value: settings.restoreTransposition,
            onChanged: (v) => save(settings.copyWith(restoreTransposition: v)),
          ),
        ),
      ],
    );
  }
}

class _AutoscrollSettingsBody extends ConsumerWidget {
  const _AutoscrollSettingsBody({this.highlightKey, this.highlightNonce = 0});

  final String? highlightKey;
  final int highlightNonce;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final settings = ref.watch(libraryControllerProvider).settings;
    void save(AppSettings next) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).updateSettings(next),
      );
    }

    Widget wrap(String id, Widget child) => _HighlightableSetting(
      id: id,
      highlightKey: highlightKey,
      highlightNonce: highlightNonce,
      child: child,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _SectionLabel(s.t('Autoscroll', 'Autoprzewijanie')),
        wrap(
          'autoscroll_speed',
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.t(
                          'Default autoscroll speed',
                          'Domyślna prędkość autoprzewijania',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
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
                title: Text(
                  s.t(
                    'Auto-adjust speed',
                    'Automatyczne dopasowanie prędkości',
                  ),
                ),
                subtitle: Text(
                  s.t(
                    'Adapt scroll speed automatically when you nudge the screen',
                    'Dostosuj prędkość automatycznie, gdy ręcznie przesuniesz tekst',
                  ),
                ),
                value: settings.autoscrollSpeedAutoAdjustment,
                onChanged: (v) =>
                    save(settings.copyWith(autoscrollSpeedAutoAdjustment: v)),
              ),
            ],
          ),
        ),
        SwitchListTile(
          title: Text(
            s.t('Remember speed per song', 'Zapamiętuj prędkość na piosenkę'),
          ),
          subtitle: Text(
            s.t(
              'Save custom scroll speed for each song individually',
              'Zapisuj własną prędkość przewijania osobno dla każdej piosenki',
            ),
          ),
          value: settings.autoscrollIndividualSpeed,
          onChanged: (v) =>
              save(settings.copyWith(autoscrollIndividualSpeed: v)),
        ),
        SwitchListTile(
          title: Text(s.t('Start automatically', 'Uruchamiaj automatycznie')),
          subtitle: Text(
            s.t(
              'Begin scrolling as soon as you open a song',
              'Rozpocznij przewijanie od razu po otwarciu piosenki',
            ),
          ),
          value: settings.autoscrollAutostart,
          onChanged: (v) => save(settings.copyWith(autoscrollAutostart: v)),
        ),
        wrap(
          'autoscroll_double_tap',
          SwitchListTile(
            key: const ValueKey<String>('autoscroll_double_tap_start_switch'),
            title: Text(
              s.t(
                'Double-tap to start autoscroll',
                'Dwukrotne dotknięcie uruchamia przewijanie',
              ),
            ),
            subtitle: Text(
              s.t(
                'Double-tap anywhere on lyrics to start scrolling (single tap stops it)',
                'Dwukrotnie dotknij tekstu, aby uruchomić przewijanie (pojedyncze zatrzymuje)',
              ),
            ),
            value: settings.autoscrollDoubleTapStart,
            onChanged: (v) =>
                save(settings.copyWith(autoscrollDoubleTapStart: v)),
          ),
        ),
        SwitchListTile(
          title: Text(
            s.t('Auto-advance to next song', 'Przejdź do następnej piosenki'),
          ),
          subtitle: Text(
            s.t(
              'Continue to the next playlist song when scroll finishes',
              'Otwórz kolejną piosenkę z playlisty po zakończeniu przewijania',
            ),
          ),
          value: settings.autoscrollForwardNextSong,
          onChanged: (v) =>
              save(settings.copyWith(autoscrollForwardNextSong: v)),
        ),
        SwitchListTile(
          title: Text(
            s.t('Show eye-focus guide line', 'Pokaż linię pomocniczą wzroku'),
          ),
          subtitle: Text(
            s.t(
              'Display a subtle horizontal reading line while scrolling',
              'Wyświetlaj subtelną poziomą linię czytania podczas przewijania',
            ),
          ),
          value: settings.autoscrollShowEyeFocus,
          onChanged: (v) => save(settings.copyWith(autoscrollShowEyeFocus: v)),
        ),
        const Divider(),
        _SectionLabel(s.t('Hardware Controls', 'Przyciski sprzętowe')),
        wrap(
          'hardware_controls',
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: Text(
                  s.t(
                    'Volume buttons adjust speed',
                    'Przyciski głośności zmieniają prędkość',
                  ),
                ),
                subtitle: Text(
                  s.t(
                    'Use hardware volume up/down to speed up or slow down',
                    'Użyj przycisków głośności w górę/dół do przyspieszania i zwalniania',
                  ),
                ),
                value: settings.autoscrollSpeedVolumeKeys,
                onChanged: (v) =>
                    save(settings.copyWith(autoscrollSpeedVolumeKeys: v)),
              ),
              ListTile(
                title: Text(
                  s.t('Headset / media button', 'Przycisk słuchawek / pilota'),
                ),
                trailing: DropdownButton<MediaButtonBehaviour>(
                  value: settings.mediaButtonBehaviour,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final b in MediaButtonBehaviour.values)
                      DropdownMenuItem(
                        value: b,
                        child: Text(_mediaBehaviourLabel(s, b)),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      save(settings.copyWith(mediaButtonBehaviour: v));
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CatalogSettingsBody extends ConsumerWidget {
  const _CatalogSettingsBody({this.highlightKey, this.highlightNonce = 0});

  final String? highlightKey;
  final int highlightNonce;

  Future<void> _editApiServerUrl(
    BuildContext context,
    WidgetRef ref,
    String currentOrigin,
  ) async {
    final s = AppStrings.of(context);
    final defaultOrigin = kDefaultApiServerOrigin;
    final savedOrigin = await showDialog<String>(
      context: context,
      builder: (_) => _ApiServerUrlDialog(
        initialOrigin: currentOrigin,
        defaultOrigin: defaultOrigin,
      ),
    );

    if (savedOrigin == null || !context.mounted) return;
    final activeOrigin = await ref
        .read(libraryControllerProvider.notifier)
        .setApiServerUrl(savedOrigin);
    if (!context.mounted) return;
    final isDefault = activeOrigin == defaultOrigin;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            isDefault
                ? s.t(
                    'API server reset to default: $activeOrigin',
                    'Przywrócono domyślny serwer API: $activeOrigin',
                  )
                : s.t(
                    'API server updated: $activeOrigin',
                    'Zaktualizowano serwer API: $activeOrigin',
                  ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final settings = library.settings;
    final syncState = library.syncState;
    final apiServerOrigin = ref.watch(apiServerOriginProvider);
    final isDefaultApiUrl = apiServerOrigin == kDefaultApiServerOrigin;
    void save(AppSettings next) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).updateSettings(next),
      );
    }

    Widget wrap(String id, Widget child) => _HighlightableSetting(
      id: id,
      highlightKey: highlightKey,
      highlightNonce: highlightNonce,
      child: child,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        wrap(
          'language_filter',
          ListTile(
            leading: const Icon(Icons.filter_list),
            title: Text(s.t('Song languages', 'Języki piosenek')),
            subtitle: Text(
              settings.excludedLanguages.isEmpty
                  ? s.t(
                      'Showing all catalog languages',
                      'Wyświetlanie wszystkich języków katalogu',
                    )
                  : s.t(
                      'Hidden: ${settings.excludedLanguages.map((e) => e.toUpperCase()).join(', ')}',
                      'Ukryte: ${settings.excludedLanguages.map((e) => e.toUpperCase()).join(', ')}',
                    ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => unawaited(showLanguageFilterSheet(context, ref)),
          ),
        ),
        SwitchListTile(
          title: Text(
            s.t('Search inside song lyrics', 'Szukaj w tekście piosenek'),
          ),
          subtitle: Text(
            s.t(
              'Include full lyric text when searching the catalog',
              'Uwzględniaj pełny tekst piosenek podczas wyszukiwania',
            ),
          ),
          value: settings.songLyricsSearch,
          onChanged: (v) => save(settings.copyWith(songLyricsSearch: v)),
        ),
        const Divider(),
        _SectionLabel(s.t('Catalog Sync', 'Synchronizacja katalogu')),
        wrap(
          'refresh_catalog_startup',
          SwitchListTile(
            key: const ValueKey<String>(
              'settings_refresh_catalog_startup_switch',
            ),
            title: Text(
              s.t(
                'Refresh catalog on startup',
                'Odświeżaj katalog przy starcie',
              ),
            ),
            subtitle: Text(
              s.t(
                'Automatically check for catalog updates when opening Songbook',
                'Automatycznie sprawdzaj aktualizacje katalogu po uruchomieniu aplikacji',
              ),
            ),
            value: settings.refreshCatalogOnStartup,
            onChanged: (v) => save(settings.copyWith(refreshCatalogOnStartup: v)),
          ),
        ),
        wrap(
          'api_server_url',
          ListTile(
            key: const ValueKey<String>('settings_api_server_url_tile'),
            leading: const Icon(Icons.dns_outlined),
            title: Text(s.t('API server URL', 'Adres serwera API')),
            subtitle: Text(
              isDefaultApiUrl
                  ? s.t(
                      '$apiServerOrigin (default)',
                      '$apiServerOrigin (domyślny)',
                    )
                  : s.t(
                      '$apiServerOrigin (custom)',
                      '$apiServerOrigin (własny)',
                    ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                unawaited(_editApiServerUrl(context, ref, apiServerOrigin)),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.sync),
          title: Text(s.t('Sync song catalog now', 'Synchronizuj katalog teraz')),
          subtitle: Text(
            s.t(
              '${library.publicSongs.length} song${library.publicSongs.length == 1 ? '' : 's'} · catalog v${syncState.catalogVersion} · rev ${syncState.lastRevision}',
              '${_formatPolishSongsCount(library.publicSongs.length)} · katalog v${syncState.catalogVersion} · rew. ${syncState.lastRevision}',
            ),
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
                                ? s.t(
                                    'Could not reach catalog server',
                                    'Nie udało się połączyć z serwerem katalogu',
                                  )
                                : s.t(
                                    'Catalog up to date (rev ${res.syncState.lastRevision})',
                                    'Katalog jest aktualny (rew. ${res.syncState.lastRevision})',
                                  ),
                          ),
                        ),
                      );
                    }
                  },
                  child: Text(s.t('Sync', 'Synchronizuj')),
                ),
        ),
        const Divider(),
        _SectionLabel(s.t('Random Song', 'Losowa piosenka')),
        SwitchListTile(
          key: const ValueKey<String>(
            'settings_random_from_opened_playlist_switch',
          ),
          title: Text(
            s.t(
              'Pick from current playlist when open',
              'Losuj z otwartej playlisty',
            ),
          ),
          subtitle: Text(
            s.t(
              'When viewing a song from a playlist, Random Song picks another song from that playlist',
              'Gdy otwarta jest piosenka z playlisty, Losowa piosenka wybierze inną z tej playlisty',
            ),
          ),
          value: settings.randomFromOpenedPlaylist,
          onChanged: (v) =>
              save(settings.copyWith(randomFromOpenedPlaylist: v)),
        ),
        SwitchListTile(
          title: Text(
            s.t(
              'Pick from your playlists and favorites only',
              'Losuj tylko z Twoich playlist i ulubionych',
            ),
          ),
          value: settings.randomPlaylistSongs,
          onChanged: (v) => save(settings.copyWith(randomPlaylistSongs: v)),
        ),
      ],
    );
  }
}

class _ApiServerUrlDialog extends StatefulWidget {
  const _ApiServerUrlDialog({
    required this.initialOrigin,
    required this.defaultOrigin,
  });

  final String initialOrigin;
  final String defaultOrigin;

  @override
  State<_ApiServerUrlDialog> createState() => _ApiServerUrlDialogState();
}

class _ApiServerUrlDialogState extends State<_ApiServerUrlDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialOrigin,
  );
  String? _errorText;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return AlertDialog(
      title: Text(s.t('API server URL', 'Adres serwera API')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.t(
                'Enter the protocol and hostname of a self-hosted Songbook server (without a path). Leave empty to use the default server.',
                'Wpisz protokół i nazwę hosta własnego serwera Songbook (bez ścieżki). Zostaw puste, aby użyć domyślnego serwera.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('settings_api_server_url_field'),
              controller: _ctrl,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: s.t('Server URL', 'Adres serwera'),
                hintText: widget.defaultOrigin,
                helperText: s.t(
                  'Default: ${widget.defaultOrigin}',
                  'Domyślnie: ${widget.defaultOrigin}',
                ),
                helperMaxLines: 2,
                errorText: _errorText,
                errorMaxLines: 2,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        TextButton(
          key: const ValueKey<String>('settings_api_server_url_reset_btn'),
          onPressed: () => Navigator.of(context).pop(''),
          child: Text(s.t('Reset', 'Resetuj')),
        ),
        FilledButton(
          key: const ValueKey<String>('settings_api_server_url_save_btn'),
          onPressed: () {
            final raw = _ctrl.text.trim();
            if (raw.isEmpty) {
              Navigator.of(context).pop('');
              return;
            }
            final normalized = normalizeApiServerOrigin(raw);
            if (normalized == null) {
              setState(() {
                _errorText = s.t(
                  'Enter only protocol and hostname (e.g. https://songbook.igrek.dev)',
                  'Wpisz tylko protokół i nazwę hosta (np. https://songbook.igrek.dev)',
                );
              });
              return;
            }
            Navigator.of(context).pop(normalized);
          },
          child: Text(s.saveLabel),
        ),
      ],
    );
  }
}

class _BackupAccountSettingsBody extends ConsumerStatefulWidget {
  const _BackupAccountSettingsBody({
    this.highlightKey,
    this.highlightNonce = 0,
  });

  final String? highlightKey;
  final int highlightNonce;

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
  bool _awaitingExternalSignIn = false;
  LegacyV1ScanResult _legacyV1Scan = LegacyV1ScanResult.empty;
  DriveFileEntry? _legacyDriveBackup;
  StreamSubscription<DriveAuthEvent>? _driveAuthSub;

  @override
  void initState() {
    super.initState();
    _driveAuthSub = ref
        .read(driveBackupClientProvider)
        .authEvents
        .listen(_onDriveAuthEvent);
    unawaited(_loadInfo());
  }

  @override
  void dispose() {
    unawaited(_driveAuthSub?.cancel());
    super.dispose();
  }

  void _onDriveAuthEvent(DriveAuthEvent event) {
    if (!mounted) return;
    final s = AppStrings.of(context);
    final wasAwaiting = _awaitingExternalSignIn;
    final wasSignedIn = _driveSignedIn;
    setState(() {
      if (event.error == null || event.signedIn) {
        _driveSignedIn = event.signedIn;
      }
      if (event.signedIn || event.error != null) {
        _awaitingExternalSignIn = false;
        _busy = false;
      }
    });
    if (event.signedIn && (wasAwaiting || !wasSignedIn)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t('Connected to Google Drive.', 'Połączono z Dyskiem Google.'),
          ),
        ),
      );
    } else if (event.error != null && wasAwaiting) {
      final isCancelled = event.error == 'access_denied';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isCancelled
                ? s.t(
                    'Google Drive sign-in was cancelled.',
                    'Logowanie na Dysk Google zostało anulowane.',
                  )
                : s.t(
                    'Google Drive sign-in failed: ${event.error}',
                    'Logowanie na Dysk Google nie powiodło się: ${event.error}',
                  ),
          ),
        ),
      );
    }
  }

  Future<void> _loadInfo() async {
    final identity = ref.read(deviceIdentityServiceProvider);
    final deviceId = await identity.readDeviceId();
    final kv = ref.read(secureKvStoreProvider);
    final cachedNickname = (await kv.read(kDeviceNicknameKvKey))?.trim() ?? '';
    final driveClient = ref.read(driveBackupClientProvider);
    await driveClient.resolveConfiguration();
    final driveSignedIn = await driveClient.isSignedIn();
    LegacyV1ScanResult legacyScan = LegacyV1ScanResult.empty;
    try {
      legacyScan = await ref
          .read(legacyV1AutoMigratorProvider)
          .inspectDeviceV1Data();
    } catch (_) {}
    DriveFileEntry? legacyDriveBackup;
    if (driveSignedIn) {
      try {
        legacyDriveBackup = await driveClient.findLegacyV1DriveBackup();
      } catch (_) {}
    }
    var resolved = cachedNickname;
    if (resolved.isEmpty) {
      resolved = CastService.generateFriendlyName();
      try {
        await kv.write(kDeviceNicknameKvKey, resolved);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _redactedDeviceId = DeviceIdentityService.redactSecret(deviceId);
      _driveSignedIn = driveSignedIn;
      _legacyV1Scan = legacyScan;
      _legacyDriveBackup = legacyDriveBackup;
      _nickname = resolved;
    });
  }

  Future<void> _saveNickname(String rawName, {bool silentOffline = false}) async {
    final s = AppStrings.of(context);
    final next = rawName.trim().isEmpty
        ? CastService.generateFriendlyName(avoid: _nickname)
        : rawName.trim();
    try {
      await ref.read(secureKvStoreProvider).write(kDeviceNicknameKvKey, next);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _nickname = next);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          silentOffline
              ? s.t('Nickname updated: $next', 'Nick zaktualizowany: $next')
              : s.t('Nickname updated', 'Nick zaktualizowany'),
        ),
      ),
    );
  }

  Future<void> _regenerateNickname() async {
    final next = CastService.generateFriendlyName(avoid: _nickname);
    await _saveNickname(next, silentOffline: true);
  }

  Future<void> _editNickname() async {
    final s = AppStrings.of(context);
    final next = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _SimpleTextDialog(
        title: s.t('Account nickname', 'Nick konta'),
        label: s.t('Display name', 'Wyświetlana nazwa'),
        initialValue: _nickname,
        confirmLabel: s.saveLabel,
        onGenerateRandom: (current) =>
            CastService.generateFriendlyName(avoid: current.trim()),
      ),
    );
    if (next == null || !mounted) return;
    await _saveNickname(next);
  }

  Future<void> _exportPortableJson() async {
    final s = AppStrings.of(context);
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
          SnackBar(
            content: Text(
              s.t('Saved backup file ($suggested)', 'Zapisano kopię ($suggested)'),
            ),
          ),
        );
        return;
      }
    }
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.t(
            'Portable backup JSON copied to clipboard',
            'Kopia zapasowa JSON skopiowana do schowka',
          ),
        ),
      ),
    );
  }

  Future<void> _importFromPickedFile() async {
    final s = AppStrings.of(context);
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
      final baseMsg = s.t(
        'Imported "${picked.name}": ${report.customSongsCount} songs, ${report.playlistsCount} playlists.',
        'Zaimportowano "${picked.name}": ${report.customSongsCount} piosenek, ${report.playlistsCount} playlist.',
      );
      final warning = picked.hadInvalidUtf8
          ? s.t(
              'Non-UTF-8 characters may be broken in "${picked.name}".',
              'Plik "${picked.name}" nie jest w UTF-8; znaki mogą być uszkodzone.',
            )
          : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: Duration(seconds: warning == null ? 4 : 7),
          content: Text(warning == null ? baseMsg : '$baseMsg · $warning'),
        ),
      );
    } catch (e) {
      if (mounted) {
        final msg = _formatSettingsError(s, e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'File import failed: $msg',
                'Import pliku nie powiódł się: $msg',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickSafBackupFolder() async {
    final s = AppStrings.of(context);
    final bridge = ref.read(platformBridgeProvider);
    final uri = await bridge.pickBackupFolder();
    if (uri == null || uri.trim().isEmpty || !mounted) return;

    String? existing;
    setState(() => _busy = true);
    try {
      existing = await bridge.readBackupFromFolder(
        folderUri: uri,
        filename: kDriveBackupFilename,
      );
    } catch (e) {
      if (mounted) {
        final msg = _formatSettingsError(s, e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Could not check local backup folder: $msg',
                'Nie udało się sprawdzić lokalnego folderu kopii: $msg',
              ),
            ),
          ),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;

    if (existing != null && existing.trim().isNotEmpty) {
      final counts = _summarizeBackupJsonCounts(existing, s);
      final detailEn = counts != null
          ? 'This folder already contains $kDriveBackupFilename ($counts).'
          : 'This folder already contains $kDriveBackupFilename.';
      final detailPl = counts != null
          ? 'Ten folder zawiera już plik $kDriveBackupFilename ($counts).'
          : 'Ten folder zawiera już plik $kDriveBackupFilename.';
      final action = await showDialog<_ExistingFolderBackupAction>(
        context: context,
        builder: (dialogContext) {
          final colorScheme = Theme.of(dialogContext).colorScheme;
          return AlertDialog(
            title: Text(
              s.t('Existing backup found', 'Znaleziono istniejącą kopię'),
            ),
            content: Text(
              s.t(
                '$detailEn Restore and merge it into this device, or overwrite it with your current library?',
                '$detailPl Przywrócić ją i połączyć z tym urządzeniem, czy nadpisać ją bieżącą biblioteką?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(_ExistingFolderBackupAction.cancel),
                child: Text(s.cancelLabel),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: colorScheme.error),
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(_ExistingFolderBackupAction.overwrite),
                child: Text(s.t('Overwrite', 'Nadpisz')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(_ExistingFolderBackupAction.restoreAndMerge),
                child: Text(s.t('Restore & merge', 'Przywróć i połącz')),
              ),
            ],
          );
        },
      );
      if (!mounted ||
          action == null ||
          action == _ExistingFolderBackupAction.cancel) {
        return;
      }
      if (action == _ExistingFolderBackupAction.restoreAndMerge) {
        final restored = await _importLocalFolderJson(existing);
        if (!restored || !mounted) return;
        final settings = ref.read(libraryControllerProvider).settings;
        await ref
            .read(libraryControllerProvider.notifier)
            .updateSettings(
              settings.copyWith(
                localBackupFolderUri: uri,
                autoBackupToLocalFolder: true,
              ),
            );
        return;
      }
    }

    final settings = ref.read(libraryControllerProvider).settings;
    await ref
        .read(libraryControllerProvider.notifier)
        .updateSettings(
          settings.copyWith(
            localBackupFolderUri: uri,
            autoBackupToLocalFolder: true,
          ),
        );
    await _backupToLocalFolder(folderUri: uri);
  }

  Future<bool> _importLocalFolderJson(String raw) async {
    final s = AppStrings.of(context);
    setState(() => _busy = true);
    try {
      final report = await ref
          .read(portableBackupServiceProvider)
          .importPortableBackupJson(raw, merge: true);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Restored ${report.customSongsCount} songs and ${report.playlistsCount} playlists from folder.',
                'Przywrócono ${report.customSongsCount} piosenek i ${report.playlistsCount} playlist z folderu.',
              ),
            ),
          ),
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        final msg = _formatSettingsError(s, e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Folder restore failed: $msg',
                'Przywracanie z folderu nie powiodło się: $msg',
              ),
            ),
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backupToLocalFolder({String? folderUri}) async {
    final s = AppStrings.of(context);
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
                  ? s.t(
                      'Saved rolling backup to local folder',
                      'Zapisano kopię w lokalnym folderze',
                    )
                  : s.t(
                      'Could not write to local backup folder',
                      'Nie udało się zapisać w lokalnym folderze',
                    ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final msg = _formatSettingsError(s, e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Folder backup failed: $msg',
                'Kopia do folderu nie powiodła się: $msg',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreFromLocalFolder() async {
    final s = AppStrings.of(context);
    final target = ref.read(libraryControllerProvider).settings.localBackupFolderUri;
    if (target == null || target.isEmpty) return;
    setState(() => _busy = true);
    String? raw;
    try {
      raw = await ref
          .read(platformBridgeProvider)
          .readBackupFromFolder(
            folderUri: target,
            filename: kDriveBackupFilename,
          );
    } catch (e) {
      if (mounted) {
        final msg = _formatSettingsError(s, e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Folder restore failed: $msg',
                'Przywracanie z folderu nie powiodło się: $msg',
              ),
            ),
          ),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (raw == null || raw.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'No backup file found in the selected folder yet.',
                'W wybranym folderze nie ma jeszcze pliku kopii.',
              ),
            ),
          ),
        );
      }
      return;
    }
    await _importLocalFolderJson(raw);
  }

  Future<void> _reimportLegacyV1FromDevice() async {
    final s = AppStrings.of(context);
    setState(() => _busy = true);
    try {
      final report = await ref
          .read(libraryControllerProvider.notifier)
          .reimportFromLegacyV1();
      final freshScan = await ref
          .read(legacyV1AutoMigratorProvider)
          .inspectDeviceV1Data();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _legacyV1Scan = freshScan;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            report == null
                ? s.t(
                    'No Songbook v1 files found on this device.',
                    'Nie znaleziono plików Songbook v1 na tym urządzeniu.',
                  )
                : s.t(
                    'Merged ${report.customSongsCount} songs, ${report.playlistsCount} playlists, ${report.favouritesCount} favorites from v1.',
                    'Połączono ${report.customSongsCount} piosenek, ${report.playlistsCount} playlist, ${report.favouritesCount} ulubionych z v1.',
                  ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Songbook v1 re-import failed: $e',
              'Ponowny import z Songbook v1 nie powiódł się: $e',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _exportRawLegacyV1Zip() async {
    final s = AppStrings.of(context);
    setState(() => _busy = true);
    try {
      final bytes = await ref
          .read(legacyV1AutoMigratorProvider)
          .exportRawV1FilesZip();
      if (!mounted) return;
      setState(() => _busy = false);
      if (bytes == null || bytes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'No Songbook v1 files found to export.',
                'Brak plików Songbook v1 do eksportu.',
              ),
            ),
          ),
        );
        return;
      }
      final saved = await ref
          .read(platformBridgeProvider)
          .saveBinaryFile(
            suggestedName: 'songbook-v1-raw-files.zip',
            bytes: bytes,
            mimeType: 'application/zip',
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? s.t(
                    'Exported songbook-v1-raw-files.zip (${_legacyV1Scan.rawFilesForExport.length} files).',
                    'Wyeksportowano songbook-v1-raw-files.zip (${_legacyV1Scan.rawFilesForExport.length} plików).',
                  )
                : s.t('Export cancelled.', 'Eksport anulowany.'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Failed to export Songbook v1 files: $e',
              'Nie udało się wyeksportować plików Songbook v1: $e',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _showLegacyV1DailyBackupsDialog() async {
    final s = AppStrings.of(context);
    final backups = _legacyV1Scan.dailyCustomSongBackups;
    if (backups.isEmpty) return;
    final chosen = await showDialog<LegacyDailyBackupInfo>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(
          s.t(
            'Songbook v1 daily backups',
            'Dzienne kopie Songbook v1',
          ),
        ),
        children: [
          for (final b in backups)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(b),
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.restore),
                title: Text(b.dateLabel),
                subtitle: Text(
                  s.t(
                    '${b.songCount} custom song(s) · ${b.filename}',
                    '${b.songCount} własnych piosenek · ${b.filename}',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final count = await ref
          .read(libraryControllerProvider.notifier)
          .restoreLegacyV1DailyBackup(chosen);
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Merged $count custom song(s) from ${chosen.dateLabel}.',
              'Połączono $count własnych piosenek z dnia ${chosen.dateLabel}.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Failed to restore daily backup: $e',
              'Nie udało się przywrócić dziennej kopii: $e',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _importLegacyV1FromDrive() async {
    final entry = _legacyDriveBackup;
    if (entry == null) return;
    final s = AppStrings.of(context);
    setState(() => _busy = true);
    try {
      final raw = await ref
          .read(driveBackupClientProvider)
          .readDriveFile(entry.id);
      final report = await ref
          .read(portableBackupServiceProvider)
          .importLegacyV1Backup(raw, merge: true);
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Imported legacy Drive backup: ${report.customSongsCount} songs, ${report.playlistsCount} playlists, ${report.favouritesCount} favorites.',
              'Zaimportowano starą kopię z Dysku: ${report.customSongsCount} piosenek, ${report.playlistsCount} playlist, ${report.favouritesCount} ulubionych.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showCommunicationErrorSnackBar(
        context,
        e,
        contextMessage: s.t(
          'Failed to import legacy Drive backup',
          'Nie udało się zaimportować starej kopii z Dysku',
        ),
      );
    }
  }

  Future<void> _importLegacyV1Dialog() async {
    final s = AppStrings.of(context);
    final result = await showDialog<({String raw, bool merge})>(
      context: context,
      builder: (dialogContext) => _ImportBackupDialog(
        title: s.t(
          'Import Legacy Android v1 (.bak)',
          'Importuj kopię ze starej wersji v1 (.bak)',
        ),
        hintText: s.t(
          'Paste the contents of your songbook-backup-*.bak file...',
          'Wklej zawartość pliku songbook-backup-*.bak...',
        ),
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
            s.t(
              'Migrated ${report.customSongsCount} songs, ${report.playlistsCount} playlists (${report.remappedLegacyCount} catalog links remapped).',
              'Przeniesiono ${report.customSongsCount} piosenek, ${report.playlistsCount} playlist (zmapowano ${report.remappedLegacyCount} powiązań).',
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        final msg = _formatSettingsError(s, e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'v1 migration failed: $msg',
                'Migracja v1 nie powiodła się: $msg',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backupToDrive() async {
    final s = AppStrings.of(context);
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(libraryControllerProvider.notifier)
          .syncWithDriveNow(forcePull: true);
      if (!mounted) return;
      final msg = result == null
          ? s.t(
              'Google Drive sync already in progress.',
              'Synchronizacja z Dyskiem Google już trwa.',
            )
          : result.upToDate
          ? s.t(
              'Google Drive is already up to date (${result.customSongsCount} custom songs).',
              'Dysk Google jest aktualny (${result.customSongsCount} własnych piosenek).',
            )
          : s.t(
              'Synced with Google Drive (${result.customSongsCount} custom songs).',
              'Zsynchronizowano z Dyskiem Google (${result.customSongsCount} własnych piosenek).',
            );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    } catch (e) {
      if (mounted) {
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Google Drive sync failed',
            'Synchronizacja z Dyskiem Google nie powiodła się',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreFromDrive() async {
    final s = AppStrings.of(context);
    if (ref.read(libraryControllerProvider).isDriveSyncing) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Google Drive sync is already in progress.',
              'Synchronizacja z Dyskiem Google jest już w toku.',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final report = await ref
          .read(libraryControllerProvider.notifier)
          .restoreFromDrive();
      if (report == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.t(
                  'No backup found in Google Drive / Songbook/',
                  'Nie znaleziono kopii w folderze Songbook/ na Dysku Google',
                ),
              ),
            ),
          );
        }
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Merged ${report.customSongsCount} songs and ${report.playlistsCount} playlists from Drive.',
                'Połączono ${report.customSongsCount} piosenek i ${report.playlistsCount} playlist z Dysku Google.',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Drive restore failed',
            'Przywracanie z Dysku nie powiodło się',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSongbookDriveFolder() async {
    final s = AppStrings.of(context);
    final driveClient = ref.read(driveBackupClientProvider);
    final bridge = ref.read(platformBridgeProvider);
    setState(() => _busy = true);
    try {
      final folderId = await driveClient.findOrCreateSongbookFolder();
      final url = 'https://drive.google.com/drive/folders/$folderId';
      final opened = await bridge.openExternalUrl(url);
      if (!opened) {
        await Clipboard.setData(ClipboardData(text: url));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.t(
                  'Songbook/ folder link copied to clipboard.',
                  'Skopiowano link do folderu Songbook/ do schowka.',
                ),
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Could not open Songbook/ folder',
            'Nie udało się otworzyć folderu Songbook/',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDisconnectDrive(DriveBackupClient driveClient) async {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          s.t('Disconnect Google Drive?', 'Odłączyć Dysk Google?'),
        ),
        content: Text(
          s.t(
            'Automatic cloud sync will stop on this device. Your songs on this device and backups already saved in Drive will stay intact.',
            'Automatyczna synchronizacja na tym urządzeniu zostanie zatrzymana. Lokalne piosenki i kopie już zapisane na Dysku pozostaną nienaruszone.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.t('Disconnect', 'Odłącz')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await driveClient.signOut();
    if (mounted) setState(() => _driveSignedIn = false);
  }

  Future<void> _deleteServerAccount() async {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          s.t('Delete server data?', 'Usunąć dane z serwera?'),
        ),
        content: Text(
          s.t(
            'This permanently deletes your submitted proposals, song requests, feedback threads, SongCast memberships, and temporary editor sync data from the server, and resets your local device ID. Your local songs on this device stay untouched.',
            'Spowoduje to trwałe usunięcie wysłanych propozycji, próśb o piosenki, wątków opinii, uczestnictwa w SongCast i tymczasowych danych synchronizacji edytora z serwera oraz zresetuje lokalne ID urządzenia. Lokalne piosenki na tym urządzeniu pozostaną nietknięte.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.t('Delete server data', 'Usuń dane z serwera')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      final identity = ref.read(deviceIdentityServiceProvider);
      if (await identity.readDeviceId() != null) {
        await ref.read(accountServiceProvider).deleteMyAccount();
      }
      await identity.resetDeviceId();
      try {
        await ref.read(secureKvStoreProvider).delete(kDeviceNicknameKvKey);
      } catch (_) {}
      ref.read(unreadFeedbackCountProvider.notifier).setCount(0);
      if (mounted) {
        setState(() {
          _nickname = '';
          _redactedDeviceId = DeviceIdentityService.redactSecret(null);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t('Server data deleted', 'Dane usunięte z serwera'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Delete server data failed',
            'Usuwanie danych z serwera nie powiodło się',
          ),
        );
      }
    }
  }

  Future<void> _signInWithGoogleDrive() async {
    final s = AppStrings.of(context);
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
        if (loopbackOk) {
          final notifier = ref.read(libraryControllerProvider.notifier);
          await notifier.enableDriveAutoSyncDefaultsIfFirstSignIn();
          unawaited(notifier.syncWithDriveNow(forcePull: true));
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.t(
                  'Google Drive sign-in did not complete.',
                  'Logowanie na Dysk Google nie zostało ukończone.',
                ),
              ),
            ),
          );
        }
        return;
      }

      // On Web use dedicated `/oauth/web/` (outside Android App Links `/app/` scope);
      // on Android use dedicated `/oauth/android` App Link so Chrome hands the
      // callback back to the native app without booting the PWA.
      final redirectUri = kIsWeb
          ? ((Uri.base.host == '127.0.0.1' || Uri.base.host == 'localhost')
                ? '${Uri.base.origin}/app/'
                : 'https://songbook.igrek.dev/oauth/web/')
          : 'https://songbook.igrek.dev/oauth/android';
      final authUri = await driveClient.beginAuthorization(
        redirectUri: redirectUri,
      );
      if (kIsWeb && redirectWebToOAuth(authUri.toString())) {
        return;
      }
      final opened = await bridge.openExternalUrl(authUri.toString());
      if (!opened) {
        await Clipboard.setData(ClipboardData(text: authUri.toString()));
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _awaitingExternalSignIn = true;
      });
      if (!opened) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Sign-in link copied to clipboard. Open it in a browser, then return here.',
                'Skopiowano link logowania do schowka. Otwórz go w przeglądarce i wróć tutaj.',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _awaitingExternalSignIn = false;
        });
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Google Drive sign-in failed',
            'Logowanie na Dysk Google nie powiodło się',
          ),
        );
      }
    }
  }

  Future<void> _cancelPendingDriveSignIn() async {
    await ref.read(driveBackupClientProvider).cancelPendingAuthorization();
    if (!mounted) return;
    setState(() {
      _awaitingExternalSignIn = false;
      _busy = false;
    });
  }

  Future<void> _pasteDriveSignInCodeManually() async {
    final s = AppStrings.of(context);
    final driveClient = ref.read(driveBackupClientProvider);
    final pasted = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _SimpleTextDialog(
        title: s.t(
          'Finish Google Drive sign-in',
          'Dokończ logowanie na Dysk Google',
        ),
        label: s.t(
          'Paste redirect URL or authorization code',
          'Wklej adres przekierowania lub kod autoryzacji',
        ),
        confirmLabel: s.t('Connect', 'Połącz'),
      ),
    );
    if (pasted == null || pasted.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final ok = await driveClient.completeAuthorizationWithCode(pasted);
      if (!mounted) return;
      if (!ok) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Could not complete sign-in.',
                'Nie udało się ukończyć logowania.',
              ),
            ),
          ),
        );
      } else {
        final notifier = ref.read(libraryControllerProvider.notifier);
        await notifier.enableDriveAutoSyncDefaultsIfFirstSignIn();
        unawaited(notifier.syncWithDriveNow(forcePull: true));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showCommunicationErrorSnackBar(
        context,
        e,
        contextMessage: s.t(
          'Google Drive sign-in failed',
          'Logowanie na Dysk Google nie powiodło się',
        ),
      );
    }
  }

  String _formatBackupTime(AppStrings s, int ms) {
    if (ms <= 0) return s.t('Not backed up yet', 'Brak kopii');
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${s.t('Last backup', 'Ostatnia kopia')}: ${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final driveClient = ref.watch(driveBackupClientProvider);
    final bridge = ref.watch(platformBridgeProvider);
    final settings = ref.watch(libraryControllerProvider).settings;
    final colorScheme = Theme.of(context).colorScheme;

    Widget wrap(String id, Widget child) => _HighlightableSetting(
      id: id,
      highlightKey: widget.highlightKey,
      highlightNonce: widget.highlightNonce,
      child: child,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (_busy) const LinearProgressIndicator(),
        _SectionLabel(s.t('Device Account', 'Konto urządzenia')),
        wrap(
          'account_nickname',
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(s.t('Display nickname', 'Wyświetlany nick')),
                subtitle: Text(
                  _nickname.isEmpty ? '...' : _nickname,
                  key: const ValueKey<String>('settings_nickname_value'),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey<String>(
                        'settings_regenerate_nickname_btn',
                      ),
                      tooltip: s.t(
                        'Generate random name',
                        'Wygeneruj losową nazwę',
                      ),
                      icon: const Icon(Icons.refresh),
                      onPressed: () => unawaited(_regenerateNickname()),
                    ),
                    const Icon(Icons.edit_outlined),
                  ],
                ),
                onTap: _editNickname,
              ),
              ListTile(
                leading: const Icon(Icons.fingerprint),
                title: Text(
                  s.t('Anonymous device ID', 'Anonimowe ID urządzenia'),
                ),
                subtitle: Text(_redactedDeviceId),
              ),
            ],
          ),
        ),
        if (driveClient.isConfigured) ...[
          const Divider(),
          wrap(
            'cloud_backup',
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Text(
                    s.t(
                      'Cloud Sync & Backup',
                      'Synchronizacja i kopia w chmurze',
                    ),
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(color: colorScheme.primary),
                  ),
                ),
                if (!_driveSignedIn) ...[
                  ListTile(
                    leading: const Icon(Icons.add_to_drive),
                    title: Text(
                      s.t('Sign in with Google', 'Zaloguj przez Google'),
                    ),
                    subtitle: Text(
                      s.t(
                        'Automatically back up and sync custom songs, playlists, and favorites in your Songbook/ Drive folder',
                        'Automatycznie twórz kopię i synchronizuj własne piosenki, playlisty i ulubione w folderze Songbook/ na Dysku Google',
                      ),
                    ),
                    trailing: FilledButton(
                      onPressed: (_busy || _awaitingExternalSignIn)
                          ? null
                          : _signInWithGoogleDrive,
                      child: Text(s.t('Sign in', 'Zaloguj')),
                    ),
                  ),
                  if (_awaitingExternalSignIn)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Card(
                        key: const ValueKey<String>('drive_waiting_card'),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      s.t(
                                        'Waiting for Google sign-in in browser...',
                                        'Oczekiwanie na logowanie Google w przeglądarce...',
                                      ),
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodyMedium,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  TextButton(
                                    onPressed: _cancelPendingDriveSignIn,
                                    child: Text(s.cancelLabel),
                                  ),
                                  TextButton(
                                    onPressed: _pasteDriveSignInCodeManually,
                                    child: Text(
                                      s.t(
                                        'Enter code manually',
                                        'Wpisz kod ręcznie',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ] else ...[
                  SwitchListTile(
                    key: const ValueKey<String>(
                      'cloud_sync_custom_songs_switch',
                    ),
                    title: Text(
                      s.t(
                        'Sync custom songs after edits',
                        'Synchronizuj własne piosenki po zmianach',
                      ),
                    ),
                    subtitle: Text(
                      s.t(
                        'Automatically sync custom songs across devices (songbook-custom-songs.json)',
                        'Automatycznie synchronizuj własne piosenki między urządzeniami (songbook-custom-songs.json)',
                      ),
                    ),
                    value: settings.keepCustomSongsInSync,
                    onChanged: (v) => unawaited(
                      ref
                          .read(libraryControllerProvider.notifier)
                          .updateSettings(
                            settings.copyWith(keepCustomSongsInSync: v),
                            triggerAutoBackup: false,
                          ),
                    ),
                  ),
                  SwitchListTile(
                    key: const ValueKey<String>('cloud_auto_sync_switch'),
                    title: Text(
                      s.t(
                        'Sync settings automatically',
                        'Synchronizuj ustawienia automatycznie',
                      ),
                    ),
                    subtitle: Text(
                      s.t(
                        'Automatically back up and sync settings, favorites, playlists, and song preferences (songbook-settings.json)',
                        'Automatycznie synchronizuj ustawienia, ulubione, playlisty i preferencje piosenek (songbook-settings.json)',
                      ),
                    ),
                    value: settings.syncBackupAutomatically,
                    onChanged: (v) => unawaited(
                      ref
                          .read(libraryControllerProvider.notifier)
                          .updateSettings(
                            settings.copyWith(syncBackupAutomatically: v),
                            triggerAutoBackup: false,
                          ),
                    ),
                  ),
                  SwitchListTile(
                    key: const ValueKey<String>('cloud_sync_on_startup_switch'),
                    title: Text(
                      s.t(
                        'Sync settings and songs on startup',
                        'Synchronizuj ustawienia i piosenki przy starcie',
                      ),
                    ),
                    subtitle: Text(
                      s.t(
                        'Runs in the background if no sync happened in the last 24 hours',
                        'Działa w tle, jeśli w ciągu ostatnich 24 godzin nie było synchronizacji',
                      ),
                    ),
                    value: settings.syncDriveOnStartup,
                    onChanged: (v) => unawaited(
                      ref
                          .read(libraryControllerProvider.notifier)
                          .updateSettings(
                            settings.copyWith(syncDriveOnStartup: v),
                            triggerAutoBackup: false,
                          ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.sync),
                    title: Text(
                      s.t(
                        'Sync with Google Drive now',
                        'Synchronizuj z Dyskiem Google teraz',
                      ),
                    ),
                    subtitle: Text(
                      s.t(
                        'Two-way merge of custom songs & settings files · ${_formatBackupTime(s, settings.lastDriveBackupTimestamp)}',
                        'Dwukierunkowe łączenie plików własnych piosenek i ustawień · ${_formatBackupTime(s, settings.lastDriveBackupTimestamp)}',
                      ),
                    ),
                    onTap: _busy ? null : _backupToDrive,
                  ),
                  ListTile(
                    leading: const Icon(Icons.cloud_download_outlined),
                    title: Text(
                      s.t(
                        'Restore & merge from Google Drive',
                        'Przywróć i połącz z Dysku Google',
                      ),
                    ),
                    onTap: _busy ? null : _restoreFromDrive,
                  ),
                  wrap(
                    'shared_resources',
                    ListTile(
                      key: const ValueKey<String>(
                        'settings_manage_shared_resources_tile',
                      ),
                      leading: const Icon(Icons.share_outlined),
                      title: Text(
                        s.t('Shared resources', 'Udostępnione zasoby'),
                      ),
                      subtitle: Text(
                        s.t(
                          'View and revoke public Google Drive share links',
                          'Przeglądaj i cofaj publiczne linki udostępniania z Dysku Google',
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => unawaited(
                        showManageSharedResourcesSheet(context, ref),
                      ),
                    ),
                  ),
                  ListTile(
                    key: const ValueKey<String>('open_drive_folder_btn'),
                    leading: const Icon(Icons.folder_open_outlined),
                    title: Text(
                      s.t(
                        'Open Sync Data folder',
                        'Otwórz folder danych synchronizacji',
                      ),
                    ),
                    subtitle: Text(
                      s.t(
                        'Open the Songbook folder in Google Drive',
                        'Otwórz folder Songbook na Dysku Google',
                      ),
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: _busy ? null : _openSongbookDriveFolder,
                  ),
                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: Text(
                      s.t('Disconnect Google Drive', 'Odłącz Dysk Google'),
                    ),
                    onTap: () => unawaited(_confirmDisconnectDrive(driveClient)),
                  ),
                ],
              ],
            ),
          ),
        ],
        const Divider(),
        _SectionLabel(s.t('Portable Backups & Migration', 'Kopie zapasowe i migracja')),
        wrap(
          'portable_backup',
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: Text(
              s.t('Export portable backup (JSON)', 'Eksportuj kopię (JSON)'),
            ),
            subtitle: Text(
              bridge.supportsNativeFilePicker
                  ? s.t(
                      'Save songbook-backup.json with all songs, playlists, favorites, and settings',
                      'Zapisz songbook-backup.json ze wszystkimi piosenkami, playlistami, ulubionymi i ustawieniami',
                    )
                  : s.t(
                      'Copy all custom songs, playlists, favorites, tweaks, and settings',
                      'Skopiuj wszystkie własne piosenki, playlisty, ulubione i ustawienia',
                    ),
            ),
            onTap: _exportPortableJson,
          ),
        ),
        if (bridge.supportsNativeFilePicker)
          ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: Text(
              s.t(
                'Import backup file (.json or v1 .bak)',
                'Importuj plik kopii (.json lub v1 .bak)',
              ),
            ),
            subtitle: Text(
              s.t(
                'Pick a local backup file to merge into your library',
                'Wybierz lokalny plik kopii, aby połączyć z biblioteką',
              ),
            ),
            onTap: _importFromPickedFile,
          ),
        ListTile(
          leading: const Icon(Icons.history_edu_outlined),
          title: Text(
            s.t(
              'Import legacy Android v1 backup (.bak)',
              'Importuj kopię ze starej wersji v1 (.bak)',
            ),
          ),
          subtitle: Text(
            s.t(
              'Migrate songs, playlists, favorites, and transpositions from Songbook v1',
              'Przenieś piosenki, playlisty, ulubione i transpozycje z Songbooka v1',
            ),
          ),
          onTap: _importLegacyV1Dialog,
        ),
        if (_legacyV1Scan.hasAnyData || _legacyDriveBackup != null) ...[
          const Divider(),
          _SectionLabel(
            s.t(
              'Songbook v1 Data Recovery',
              'Odzyskiwanie danych z Songbook v1',
            ),
          ),
          if (_legacyV1Scan.hasAnyData) ...[
            ListTile(
              key: const ValueKey<String>('v1_recovery_reimport_tile'),
              leading: const Icon(Icons.restore_page_outlined),
              title: Text(
                s.t(
                  'Re-import from Songbook v1 (safe merge)',
                  'Ponów import z Songbook v1 (bezpieczne łączenie)',
                ),
              ),
              subtitle: Text(
                s.t(
                  'Original v1 files are preserved on this device (${_legacyV1Scan.filesByName.length} files, ${_legacyV1Scan.dailyCustomSongBackups.length} daily backups)',
                  'Oryginalne pliki v1 są zachowane na urządzeniu (${_legacyV1Scan.filesByName.length} plików, ${_legacyV1Scan.dailyCustomSongBackups.length} dziennych kopii)',
                ),
              ),
              onTap: _busy ? null : _reimportLegacyV1FromDevice,
            ),
            ListTile(
              key: const ValueKey<String>('v1_recovery_export_zip_tile'),
              leading: const Icon(Icons.archive_outlined),
              title: Text(
                s.t(
                  'Extract original v1 files (ZIP)',
                  'Wyodrębnij oryginalne pliki v1 (ZIP)',
                ),
              ),
              subtitle: Text(
                s.t(
                  'Save untouched v1 JSON and backup files out of app storage',
                  'Zapisz nienaruszone pliki JSON i kopie z v1 poza pamięcią aplikacji',
                ),
              ),
              onTap: _busy ? null : _exportRawLegacyV1Zip,
            ),
            if (_legacyV1Scan.dailyCustomSongBackups.isNotEmpty)
              ListTile(
                key: const ValueKey<String>('v1_recovery_daily_backups_tile'),
                leading: const Icon(Icons.history),
                title: Text(
                  s.t(
                    'Restore from v1 daily backup',
                    'Przywróć z dziennej kopii v1',
                  ),
                ),
                subtitle: Text(
                  s.t(
                    '${_legacyV1Scan.dailyCustomSongBackups.length} snapshot(s) available (latest: ${_legacyV1Scan.dailyCustomSongBackups.first.dateLabel})',
                    'Dostępne kopie: ${_legacyV1Scan.dailyCustomSongBackups.length} (najnowsza: ${_legacyV1Scan.dailyCustomSongBackups.first.dateLabel})',
                  ),
                ),
                onTap: _busy ? null : _showLegacyV1DailyBackupsDialog,
              ),
          ],
          if (_legacyDriveBackup != null)
            ListTile(
              key: const ValueKey<String>('v1_recovery_drive_bak_tile'),
              leading: const Icon(Icons.cloud_download_outlined),
              title: Text(
                s.t(
                  'Import legacy v1 Drive backup (songbook-backup.bak)',
                  'Importuj starą kopię v1 z Dysku (songbook-backup.bak)',
                ),
              ),
              subtitle: Text(
                s.t(
                  'Found in your Google Drive · safely merges into your current library',
                  'Znaleziono na Twoim Dysku Google · bezpiecznie połączy z bieżącą biblioteką',
                ),
              ),
              onTap: _busy ? null : _importLegacyV1FromDrive,
            ),
        ],
        if (bridge.supportsSafFolderBackup) ...[
          const Divider(),
          _SectionLabel(
            s.t(
              'Automatic Local Folder Backup',
              'Automatyczna kopia w folderze lokalnym',
            ),
          ),
          wrap(
            'local_folder_backup',
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: Text(
                settings.localBackupFolderUri == null
                    ? s.t(
                        'Choose local backup folder',
                        'Wybierz lokalny folder kopii',
                      )
                    : s.t(
                        'Backup folder connected',
                        'Folder kopii połączony',
                      ),
              ),
              subtitle: Text(
                settings.localBackupFolderUri != null
                    ? formatSafFolderUri(settings.localBackupFolderUri!)
                    : s.t(
                        'Connect a folder for $kDriveBackupFilename. If a backup already exists there, you will be asked before overwriting.',
                        'Połącz folder na plik $kDriveBackupFilename. Jeśli kopia już istnieje, zapytamy przed nadpisaniem.',
                      ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: _pickSafBackupFolder,
            ),
          ),
          if (settings.localBackupFolderUri != null) ...[
            SwitchListTile(
              title: Text(s.t('Auto-backup to folder', 'Auto-kopia do folderu')),
              subtitle: Text(
                s.t(
                  'Keep songbook-backup-v2.json updated automatically',
                  'Automatycznie aktualizuj plik songbook-backup-v2.json',
                ),
              ),
              value: settings.autoBackupToLocalFolder,
              onChanged: (v) => unawaited(
                ref
                    .read(libraryControllerProvider.notifier)
                    .updateSettings(
                      settings.copyWith(autoBackupToLocalFolder: v),
                    ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.save_outlined),
              title: Text(
                s.t('Back up to folder now', 'Zapisz kopię w folderze teraz'),
              ),
              onTap: () => unawaited(_backupToLocalFolder()),
            ),
            ListTile(
              leading: const Icon(Icons.restore_outlined),
              title: Text(
                s.t('Restore & merge from folder', 'Przywróć i połącz z folderu'),
              ),
              onTap: _restoreFromLocalFolder,
            ),
          ],
        ],
        const Divider(),
        _SectionLabel(s.t('Editor', 'Edytor')),
        wrap(
          'editor_version_history',
          SwitchListTile(
            key: const ValueKey<String>('editor_keep_version_history_switch'),
            title: Text(
              s.t(
                'Keep editor version history',
                'Zachowuj historię wersji w edytorze',
              ),
            ),
            subtitle: Text(
              s.t(
                'Save up to 10 automatic local rollback snapshots whenever you edit a custom song',
                'Zapisuj automatycznie do 10 lokalnych kopii wersji przy każdej edycji własnej piosenki',
              ),
            ),
            value: settings.editorKeepVersionHistory,
            onChanged: (v) => unawaited(
              ref
                  .read(libraryControllerProvider.notifier)
                  .updateSettings(
                    settings.copyWith(editorKeepVersionHistory: v),
                  ),
            ),
          ),
        ),
        wrap(
          'editor_autosave_drafts',
          SwitchListTile(
            key: const ValueKey<String>('editor_autosave_drafts_switch'),
            title: Text(
              s.t('Autosave editor drafts', 'Autozapis szkiców w edytorze'),
            ),
            subtitle: Text(
              s.t(
                'Save unsaved changes locally while editing so you can restore them if the app closes in the background',
                'Zapisuj lokalnie niezapisane zmiany podczas edycji, aby móc je przywrócić po zamknięciu aplikacji w tle',
              ),
            ),
            value: settings.editorAutosaveDrafts,
            onChanged: (v) => unawaited(
              ref
                  .read(libraryControllerProvider.notifier)
                  .updateSettings(
                    settings.copyWith(editorAutosaveDrafts: v),
                  ),
            ),
          ),
        ),
        const Divider(),
        _SectionLabel(s.t('Privacy & Data', 'Prywatność i dane')),
        ListTile(
          leading: Icon(Icons.delete_forever_outlined, color: colorScheme.error),
          title: Text(
            s.t('Delete my server data', 'Usuń moje dane z serwera'),
            style: TextStyle(color: colorScheme.error),
          ),
          subtitle: Text(
            s.t(
              'Remove proposals, song requests, feedback threads, and live session data from ${formatApiServerHost(ref.watch(apiBaseUrlProvider))}, and reset this device ID',
              'Usuń propozycje, prośby o piosenki, wątki opinii i dane sesji z ${formatApiServerHost(ref.watch(apiBaseUrlProvider))} oraz zresetuj ID urządzenia',
            ),
          ),
          onTap: _deleteServerAccount,
        ),
      ],
    );
  }
}

class _AboutHelpSettingsBody extends ConsumerWidget {
  const _AboutHelpSettingsBody({this.highlightKey, this.highlightNonce = 0});

  final String? highlightKey;
  final int highlightNonce;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final inAppReviewSupported =
        ref.watch(inAppReviewSupportedProvider).value ?? false;
    final isWebRuntime = ref.watch(isWebRuntimeProvider);
    final webInstallTarget = ref.watch(webInstallTargetProvider);

    Widget wrap(String id, Widget child) => _HighlightableSetting(
      id: id,
      highlightKey: highlightKey,
      highlightNonce: highlightNonce,
      child: child,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (inAppReviewSupported)
          wrap(
            'rate_app',
            ListTile(
              key: const ValueKey<String>('settings_about_rate_app_tile'),
              leading: const Icon(Icons.star_outline),
              title: Text(s.t('Rate the app', 'Oceń aplikację')),
              subtitle: Text(
                s.t(
                  'Rate Songbook on Google Play',
                  'Oceń Songbooka w Google Play',
                ),
              ),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => unawaited(openGooglePlayStoreRating(ref)),
            ),
          ),
        if (isWebRuntime)
          wrap(
            'install_web_app',
            ListTile(
              key: const ValueKey<String>('settings_about_install_pwa_tile'),
              leading: const Icon(Icons.install_mobile_outlined),
              title: Text(
                s.t('Install as a Web App', 'Zainstaluj jako aplikację webową'),
              ),
              subtitle: Text(
                s.t(
                  'Add Songbook to your home screen or desktop',
                  'Dodaj Songbooka do ekranu głównego lub pulpitu',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(
                showInstallWebAppDialog(context, target: webInstallTarget),
              ),
            ),
          ),
        wrap(
          'songbook_website',
          ListTile(
            key: const ValueKey<String>('settings_about_website_tile'),
            leading: const Icon(Icons.public_outlined),
            title: Text(
              s.t('Songbook website', 'Strona główna Songbooka'),
            ),
            subtitle: const Text('https://songbook.igrek.dev/'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => unawaited(
              ref
                  .read(platformBridgeProvider)
                  .openExternalUrl('https://songbook.igrek.dev/'),
            ),
          ),
        ),
        wrap(
          'user_manual',
          ListTile(
            key: const ValueKey<String>('settings_about_manual_tile'),
            leading: const Icon(Icons.menu_book_outlined),
            title: Text(
              s.t('Songbook Manual', 'Podręcznik Songbooka'),
            ),
            subtitle: const Text('https://igrek51.github.io/songbook/'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => unawaited(
              ref
                  .read(platformBridgeProvider)
                  .openExternalUrl('https://igrek51.github.io/songbook/'),
            ),
          ),
        ),
        wrap(
          'chord_format_guide',
          ListTile(
            leading: const Icon(Icons.school_outlined),
            title: Text(
              s.t('Chord format guide', 'Poradnik formatowania akordów'),
            ),
            subtitle: Text(
              s.t(
                'Learn how inline chords and guitar tabs work across screen sizes',
                'Zobacz jak działają akordy w tekście i tabulatury na różnych ekranach',
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => unawaited(context.push(AppRoutes.editorTutorial)),
          ),
        ),
        wrap(
          'keyboard_shortcuts',
          ListTile(
            leading: const Icon(Icons.keyboard_outlined),
            title: Text(s.t('Keyboard shortcuts', 'Skróty klawiszowe')),
            subtitle: Text(
              s.t(
                'Desktop, Web, and Android TV key bindings (?)',
                'Skróty na komputer, przeglądarkę i Android TV (?)',
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => unawaited(showKeyboardShortcutsDialog(context)),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.forum_outlined),
          title: Text(s.t('Feedback', 'Kontakt')),
          subtitle: Text(
            s.t(
              'Report issues or send anonymous feedback',
              'Zgłoś błąd lub wyślij anonimową opinię',
            ),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(context.push(AppRoutes.feedback)),
        ),
        const Divider(),
        Builder(
          builder: (context) {
            final buildInfo = formatAppBuildInfo();
            final fullVersion = formatFullAppVersion();
            final catalogSummary = s.t(
              'Catalog v${library.syncState.catalogVersion} · rev ${library.syncState.lastRevision} · ${library.publicSongs.length} song${library.publicSongs.length == 1 ? '' : 's'}',
              'Katalog v${library.syncState.catalogVersion} · rew. ${library.syncState.lastRevision} · ${_formatPolishSongsCount(library.publicSongs.length)}',
            );
            final subtitleText = buildInfo.isEmpty
                ? catalogSummary
                : '${s.t('Build: $buildInfo', 'Kompilacja: $buildInfo')}\n$catalogSummary';
            return ListTile(
              key: const ValueKey<String>('settings_about_version_tile'),
              leading: const Icon(Icons.info_outline),
              title: Text(
                s.t(
                  'Songbook version $kAppVersion',
                  'Songbook wersja $kAppVersion',
                ),
              ),
              subtitle: Text(subtitleText),
              isThreeLine: buildInfo.isNotEmpty,
              onTap: () {
                unawaited(Clipboard.setData(ClipboardData(text: fullVersion)));
                ScaffoldMessenger.maybeOf(context)
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        s.t(
                          'Copied version $fullVersion',
                          'Skopiowano wersję $fullVersion',
                        ),
                      ),
                    ),
                  );
              },
            );
          },
        ),
        wrap(
          'author_info',
          ListTile(
            key: const ValueKey<String>('settings_about_author_tile'),
            leading: const Icon(Icons.person_outline),
            title: Text(
              s.t('Author: Ireneusz Szulc', 'Autor: Ireneusz Szulc'),
            ),
            subtitle: const Text('https://github.com/igrek51'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => unawaited(
              ref
                  .read(platformBridgeProvider)
                  .openExternalUrl('https://github.com/igrek51'),
            ),
          ),
        ),
        wrap(
          'source_code',
          ListTile(
            key: const ValueKey<String>('settings_about_github_repo_tile'),
            leading: const Icon(Icons.code),
            title: Text(
              s.t(
                'Source code (Free & Open-Source)',
                'Kod źródłowy (Darmowy i otwarty)',
              ),
            ),
            subtitle: const Text('https://github.com/igrek51/songbook'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => unawaited(
              ref
                  .read(platformBridgeProvider)
                  .openExternalUrl('https://github.com/igrek51/songbook'),
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.history_edu_outlined),
          title: Text(s.t('Changelog', 'Historia zmian')),
          subtitle: Text(
            s.t(
              'View release notes and version history',
              'Zobacz listę nowości i historię wersji',
            ),
          ),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => unawaited(
            ref
                .read(platformBridgeProvider)
                .openExternalUrl(kSongbookChangelogUrl),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: Text(s.t('Privacy policy', 'Polityka prywatności')),
          subtitle: const Text('https://songbook.igrek.dev/privacy'),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => unawaited(
            ref
                .read(platformBridgeProvider)
                .openExternalUrl('https://songbook.igrek.dev/privacy'),
          ),
        ),
        const Divider(),
        wrap(
          'admin_secret',
          ListTile(
            leading: const Icon(Icons.terminal_outlined),
            title: Text(
              s.t('Diagnostics commands', 'Komendy diagnostyczne'),
            ),
            subtitle: Text(
              s.t(
                'Power-user diagnostics and quick commands',
                'Diagnostyka i szybkie polecenia tekstowe',
              ),
            ),
            onTap: () => unawaited(showSecretCommandsDialog(context)),
          ),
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
    this.onGenerateRandom,
  });

  final String title;
  final String label;
  final String confirmLabel;
  final String initialValue;
  final String Function(String current)? onGenerateRandom;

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
    final s = AppStrings.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
          suffixIcon: widget.onGenerateRandom == null
              ? null
              : IconButton(
                  key: const ValueKey<String>('dialog_regenerate_name_btn'),
                  tooltip: s.t(
                    'Generate random name',
                    'Wygeneruj losową nazwę',
                  ),
                  icon: const Icon(Icons.refresh),
                  onPressed: () {
                    final next = widget.onGenerateRandom!(_ctrl.text);
                    _ctrl.text = next;
                    _ctrl.selection = TextSelection.collapsed(
                      offset: next.length,
                    );
                  },
                ),
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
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
    final s = AppStrings.of(context);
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
              title: Text(s.t('Merge with existing data', 'Połącz z istniejącymi danymi')),
              subtitle: Text(
                s.t(
                  'Keep current songs/playlists and merge incoming items',
                  'Zachowaj obecne piosenki/playlisty i dołącz zaimportowane',
                ),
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
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop((raw: _ctrl.text, merge: _merge)),
          child: Text(s.t('Import', 'Importuj')),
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

String _mediaBehaviourLabel(AppStrings s, MediaButtonBehaviour b) {
  return switch (b) {
    MediaButtonBehaviour.scrollDownNextSong => s.t(
      'Scroll & next song',
      'Przewijaj i następna piosenka',
    ),
    MediaButtonBehaviour.scrollDown => s.t('Scroll down', 'Przewijaj w dół'),
    MediaButtonBehaviour.nextSong => s.t('Next song', 'Następna piosenka'),
    MediaButtonBehaviour.doNothing => s.t('Do nothing', 'Nic nie rób'),
  };
}

String _homeScreenLabel(AppStrings s, HomeScreenPreference pref) {
  return switch (pref) {
    HomeScreenPreference.topSongs => s.t('Top Songs', 'Najpopularniejsze'),
    HomeScreenPreference.songTree => s.tabArtists,
    HomeScreenPreference.songSearch => s.tabSearch,
    HomeScreenPreference.latestSongs => s.tabLatest,
    HomeScreenPreference.playlists => s.drawerPlaylists,
    HomeScreenPreference.customSongs => s.drawerMySongs,
    HomeScreenPreference.favourites => s.drawerFavourites,
    HomeScreenPreference.history => s.drawerHistory,
    HomeScreenPreference.lastSong => s.t(
      'Last opened song',
      'Ostatnio otwarta piosenka',
    ),
  };
}

String _formatPolishSongsCount(int count) {
  if (count == 1) return '1 piosenka';
  final mod10 = count % 10;
  final mod100 = count % 100;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$count piosenki';
  }
  return '$count piosenek';
}

/// Converts a raw Android SAF `content://...` tree URI into a clean readable
/// folder path (e.g. `Documents/Songbook`).
String formatSafFolderUri(String rawUri) {
  final trimmed = rawUri.trim();
  if (!trimmed.startsWith('content://')) return trimmed;
  try {
    final decoded = Uri.decodeComponent(trimmed);
    final treeIdx = decoded.indexOf('/tree/');
    var tail = treeIdx >= 0 ? decoded.substring(treeIdx + 6) : decoded;
    final docIdx = tail.indexOf('/document/');
    if (docIdx >= 0) {
      tail = tail.substring(docIdx + 10);
    }
    final colonIdx = tail.lastIndexOf(':');
    if (colonIdx >= 0) {
      final volume = tail.substring(0, colonIdx);
      final path = tail.substring(colonIdx + 1);
      if (path.isNotEmpty) {
        return volume == 'primary' ? path : '$volume/$path';
      }
      if (volume.isNotEmpty) return volume;
    }
    return tail.isEmpty ? trimmed : tail;
  } catch (_) {
    return trimmed;
  }
}

String _formatSettingsError(AppStrings s, Object error) {
  if (error is FormatException) {
    return s.t(
      'Invalid or corrupted backup file format.',
      'Nieprawidłowy lub uszkodzony format pliku kopii.',
    );
  }
  return formatErrorSummary(s, error);
}

enum _ExistingFolderBackupAction { cancel, restoreAndMerge, overwrite }

String? _summarizeBackupJsonCounts(String raw, AppStrings s) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final songs = decoded['custom_songs'];
    final playlists = decoded['playlists'];
    final songCount = songs is List ? songs.length : null;
    final playlistCount = playlists is List ? playlists.length : null;
    if (songCount == null && playlistCount == null) return null;
    return s.t(
      '${songCount ?? 0} songs, ${playlistCount ?? 0} playlists',
      '${songCount ?? 0} piosenek, ${playlistCount ?? 0} playlist',
    );
  } catch (_) {
    return null;
  }
}
