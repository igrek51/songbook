import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/models/enums.dart';

/// Supported UI locales (`en` English default, `pl` Polish).
const List<Locale> kSupportedAppLocales = <Locale>[
  Locale('en'),
  Locale('pl'),
];

/// Locales where legacy Android Songbook v1 auto-selected German (`H`/`B`)
/// chord notation on first launch.
const Set<String> kGermanNotationLanguageCodes = <String>{
  'pl',
  'de',
  'da',
  'sv',
  'no',
  'nb',
  'nn',
  'is',
  'et',
  'fi',
  'sr',
  'hr',
  'bs',
  'sl',
  'sk',
  'cs',
  'hu',
};

/// Returns the default [ChordsNotation] for a device's [languageCode].
ChordsNotation defaultNotationForLocale(String languageCode) {
  final code = languageCode.trim().toLowerCase().split(RegExp(r'[-_]')).first;
  if (kGermanNotationLanguageCodes.contains(code)) {
    return ChordsNotation.german;
  }
  return ChordsNotation.english;
}

/// Maps `AppSettings.appLanguage` (`''`, `'en'`, `'pl'`) to a Flutter [Locale]
/// or `null` for system default.
Locale? localeFromAppLanguage(String appLanguage) {
  final code = appLanguage.trim().toLowerCase();
  return switch (code) {
    'en' => const Locale('en'),
    'pl' => const Locale('pl'),
    _ => null,
  };
}

/// Lightweight, zero-codegen English & Polish localization bundle for Songbook.
class AppStrings {
  const AppStrings(this.locale);

  final Locale locale;

  bool get isPolish => locale.languageCode.toLowerCase() == 'pl';

  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();

  static AppStrings of(BuildContext context) {
    return Localizations.of<AppStrings>(context, AppStrings) ??
        const AppStrings(Locale('en'));
  }

  String _t(String en, String pl) => isPolish ? pl : en;

  /// Inline English/Polish helper for screen-specific labels and messages.
  String t(String en, String pl) => isPolish ? pl : en;

  // App & Navigation
  String get appTitle => 'Songbook';
  String get appSubtitle => _t('Lyrics & Chords', 'Teksty i akordy');
  String get tabTop => _t('Top', 'Top');
  String get tabSearch => _t('Search', 'Szukaj');
  String get tabArtists => _t('Artists', 'Artyści');
  String get tabLatest => _t('Latest', 'Najnowsze');
  String get tabMySongs => _t('My Songs', 'Moje');
  String get drawerMySongs => _t('My Songs', 'Moje Piosenki');
  String get tabPlaylists => _t('Playlists', 'Playlisty');
  String get tabHistory => _t('History', 'Historia');

  String get drawerSectionBrowse => _t('Browse', 'Przeglądaj');
  String get drawerSectionSongs => _t('Songs', 'Piosenki');
  String get drawerSectionLibrary => _t('Library', 'Biblioteka');
  String get drawerSectionTools => _t('Tools', 'Narzędzia');

  String get drawerRandom => _t('Random', 'Losowa');
  String get drawerPlaylists => _t('Playlists', 'Playlisty');
  String get drawerFavourites => _t('Favorites', 'Ulubione');
  String get drawerHistory => _t('History', 'Historia');
  String get drawerMyProposals => _t('My Proposals', 'Moje propozycje');
  String get drawerSongCast => _t('SongCast', 'SongCast');
  String get drawerChordDiagrams => _t('Chord Diagrams', 'Diagramy akordów');
  String get drawerTuner => _t('Chromatic Tuner', 'Stroik chromatyczny');
  String get drawerFeedback => _t('Feedback', 'Kontakt');
  String get drawerSettings => _t('Settings', 'Ustawienia');
  String get drawerAdmin => _t('Admin', 'Panel admina');

  // Common actions
  String get cancelLabel => _t('Cancel', 'Anuluj');
  String get saveLabel => _t('Save', 'Zapisz');
  String get deleteLabel => _t('Delete', 'Usuń');
  String get closeLabel => _t('Close', 'Zamknij');
  String get okLabel => _t('OK', 'OK');
  String get editLabel => _t('Edit', 'Edytuj');
  String get addLabel => _t('Add', 'Dodaj');
  String get shareLabel => _t('Share', 'Udostępnij');
  String get copyLabel => _t('Copy', 'Kopiuj');
  String get retryLabel => _t('Retry', 'Ponów');
  String get resetLabel => _t('Reset', 'Resetuj');
  String get applyLabel => _t('Apply', 'Zastosuj');
  String get doneLabel => _t('Done', 'Gotowe');
  String get createLabel => _t('Create', 'Utwórz');
  String get renameLabel => _t('Rename', 'Zmień nazwę');
  String get clearLabel => _t('Clear', 'Wyczyść');
  String get syncNowLabel => _t('Sync now', 'Synchronizuj');

  String get tooltipFilterLanguages =>
      _t('Filter languages', 'Filtruj języki piosenek');
  String get tooltipRandomSong => _t('Random song', 'Losowa piosenka');
  String get liveCastPresenting => _t('Presenting', 'Prezentujesz');
  String get liveCastSpectating => _t('Spectating', 'Oglądasz');
  String get openLabel => _t('Open', 'Otwórz');
  String get dismissLabel => _t('Dismiss', 'Zamknij');
  String get backupLabel => _t('Backup', 'Kopia');
  String get nonPersistentStorageWarning => _t(
    'Browser storage is not persistent. Back up your songs in Settings.',
    'Pamięć przeglądarki może zostać wyczyszczona. Zrób kopię w Ustawieniach.',
  );

  // Settings
  String get settingsTitle => _t('Settings', 'Ustawienia');
  String get searchSettingsHint =>
      _t('Search settings...', 'Szukaj ustawień...');
  String get appLanguageLabel => _t('App language', 'Język aplikacji');
  String get languageSystemDefault =>
      _t('System default', 'Domyślny systemowy');
  String get appearanceSection => _t('Appearance', 'Wygląd');
  String get typographySection =>
      _t('Typography & Layout', 'Czcionki i układ');
  String get startScreenLabel => _t('Start screen', 'Ekran startowy');
  String get darkLabel => _t('Dark', 'Ciemny');
  String get lightLabel => _t('Light', 'Jasny');
  String get systemLabel => _t('System', 'Systemowy');
  String get themeLabel => _t('Theme', 'Motyw');
  String get themeSubtitle => _t(
    'Choose app color theme',
    'Wybierz motyw kolorystyczny aplikacji',
  );
  String get darkThemeName => _t(
    'Dark Side of the Moon (Dark)',
    'Dark Side of the Moon (Ciemny)',
  );
  String get lightThemeName => _t(
    'Whiter Shade of Pale (Light)',
    'Whiter Shade of Pale (Jasny)',
  );
  String get pureBlackLabel => _t('Pure black (AMOLED)', 'Czysta czerń (AMOLED)');
  String get pureBlackSubtitle => _t(
    'Use true black surfaces in dark mode',
    'Użyj czystej czerni w trybie ciemnym',
  );
  String get keepScreenOnLabel => _t('Keep screen on', 'Nie wygaszaj ekranu');
  String get keepScreenOnSubtitle => _t(
    'Prevent the screen from sleeping during song preview',
    'Zapobiegaj wygaszaniu ekranu podczas podglądu piosenki',
  );
  String get horizontalScrollLabel =>
      _t('Horizontal scroll', 'Przewijanie poziome');
  String get horizontalScrollSubtitle => _t(
    'Keep long lyric lines unwrapped instead of wrapping',
    'Nie zawijaj długich wersów, przewijaj poziomo',
  );
  String get trimWhitespacesLabel =>
      _t('Trim extra whitespace', 'Przycinaj zbędne spacje');
  String get trimWhitespacesSubtitle => _t(
    'Clean up trailing spaces and tabs when rendering lyrics',
    'Usuwaj końcowe spacje i tabulatory podczas wyświetlania tekstu',
  );

  String categoryTitle(String id) {
    return switch (id) {
      'display' => _t('Display', 'Wygląd'),
      'chords' => _t('Chords', 'Akordy'),
      'autoscroll' => _t('Controls', 'Sterowanie'),
      'catalog' => _t('Catalog', 'Katalog'),
      'backup' => _t('Sync & Data', 'Synchronizacja i dane'),
      'about' => _t('About', 'O aplikacji'),
      _ => id,
    };
  }

  String categorySubtitle(String id) {
    return switch (id) {
      'display' => _t(
        'Theme, pure black, fonts, language, chords layout, top bar',
        'Motyw, czysta czerń, czcionki, język, układ akordów, pasek górny',
      ),
      'chords' => _t(
        'Notation, sharps, instrument, diagram orientation, transposition',
        'Notacja, krzyżyki, instrument, orientacja diagramów, transpozycja',
      ),
      'autoscroll' => _t(
        'Speed, eye-focus line, auto-advance, volume & media buttons',
        'Prędkość, linia wzroku, następna piosenka, głośność i przyciski',
      ),
      'catalog' => _t(
        'Song language filters, lyrics search, catalog sync, randomizer',
        'Filtry języków piosenek, szukanie w tekście, synchronizacja, losowanie',
      ),
      'backup' => _t(
        'Account nickname, Cloud Sync & Backup, JSON & v1 .bak backup, folder sync',
        'Nick konta, synchronizacja w chmurze, kopia JSON i v1 .bak, folder lokalny',
      ),
      'about' => _t(
        'Chord format guide, keyboard shortcuts, changelog, version, diagnostics',
        'Poradnik formatowania, skróty klawiszowe, historia zmian, wersja, diagnostyka',
      ),
      _ => '',
    };
  }
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'pl';

  @override
  Future<AppStrings> load(Locale locale) {
    return SynchronousFuture<AppStrings>(AppStrings(locale));
  }

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppStrings> old) => false;
}
