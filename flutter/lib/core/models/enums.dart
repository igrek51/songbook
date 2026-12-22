enum ChordsNotation {
  english(3, 'ENGLISH'),
  german(1, 'GERMAN'),
  germanIs(2, 'GERMAN_IS'),
  dutch(5, 'DUTCH'),
  solfege(4, 'SOLFEGE'),
  japanese(6, 'JAPANESE');

  const ChordsNotation(this.id, this.legacyName);

  final int id;
  final String legacyName;

  static const ChordsNotation defaultNotation = ChordsNotation.english;

  static ChordsNotation? fromId(int? id) {
    if (id == null) return null;
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }

  static ChordsNotation? fromLegacyName(String? name) {
    if (name == null || name.isEmpty) return null;
    final upper = name.toUpperCase();
    for (final value in values) {
      if (value.legacyName == upper || value.name.toUpperCase() == upper) {
        return value;
      }
    }
    return null;
  }
}

enum ColorSchemePreference {
  dark(1),
  bright(2),
  system(3);

  const ColorSchemePreference(this.id);
  final int id;

  static ColorSchemePreference fromId(int? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return ColorSchemePreference.dark;
  }
}

enum ChordsInstrument {
  guitar(1),
  ukulele(2),
  mandolin(3),
  piano(4);

  const ChordsInstrument(this.id);
  final int id;

  static ChordsInstrument fromId(int? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return ChordsInstrument.guitar;
  }
}

enum ChordsDisplayStyle {
  chordsInline(1),
  chordsAbove(2),
  chordsAlignedRight(3),
  chordsOnly(4),
  lyricsOnly(5);

  const ChordsDisplayStyle(this.id);
  final int id;

  static ChordsDisplayStyle fromId(int? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return ChordsDisplayStyle.chordsInline;
  }
}

enum ChordDiagramStyle {
  horizontal(1),
  vertical(2);

  const ChordDiagramStyle(this.id);
  final int id;

  static ChordDiagramStyle fromId(int? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return ChordDiagramStyle.horizontal;
  }
}

enum FontFamilyPreference {
  sans('sans', 'Roboto'),
  serif('serif', 'NotoSerif'),
  monospace('monospace', 'RobotoMono');

  const FontFamilyPreference(this.id, this.fontFamily);
  final String id;
  final String fontFamily;

  static FontFamilyPreference fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return FontFamilyPreference.sans;
  }
}

enum MediaButtonBehaviour {
  scrollDownNextSong(1),
  scrollDown(2),
  nextSong(3),
  doNothing(4);

  const MediaButtonBehaviour(this.id);
  final int id;

  static MediaButtonBehaviour fromId(int? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return MediaButtonBehaviour.scrollDownNextSong;
  }
}

enum CustomSongsOrdering {
  sortByTitle(1),
  sortByArtist(2),
  sortByLatest(3),
  sortByOldest(4),
  groupCategories(5),
  groupFolders(6);

  const CustomSongsOrdering(this.id);
  final int id;

  static CustomSongsOrdering fromId(int? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return CustomSongsOrdering.sortByTitle;
  }
}

enum CastScrollControl {
  none(0),
  shareScroll(1),
  slides1(2),
  slides2(3),
  slides4(4),
  slides8(5);

  const CastScrollControl(this.id);
  final int id;

  static CastScrollControl fromId(int? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return CastScrollControl.shareScroll;
  }
}

enum HomeScreenPreference {
  topSongs(1),
  songTree(2),
  songSearch(3),
  latestSongs(4),
  playlists(5),
  customSongs(6),
  favourites(7),
  history(8),
  lastSong(9);

  const HomeScreenPreference(this.id);
  final int id;

  static HomeScreenPreference fromId(int? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return HomeScreenPreference.topSongs;
  }
}

enum PreviewTopBarAction {
  transpose('transpose'),
  autoscroll('autoscroll'),
  chordDiagrams('chord_diagrams'),
  managePlaylists('manage_playlists'),
  cast('cast'),
  fullscreen('fullscreen'),
  quickSettings('quick_settings'),
  randomSong('random_song');

  const PreviewTopBarAction(this.id);
  final String id;

  static const List<PreviewTopBarAction> defaultActions = [
    PreviewTopBarAction.transpose,
    PreviewTopBarAction.autoscroll,
    PreviewTopBarAction.chordDiagrams,
    PreviewTopBarAction.managePlaylists,
    PreviewTopBarAction.cast,
    PreviewTopBarAction.fullscreen,
    PreviewTopBarAction.quickSettings,
    PreviewTopBarAction.randomSong,
  ];

  static PreviewTopBarAction? fromId(String? id) {
    if (id == 'favourite') return PreviewTopBarAction.managePlaylists;
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}
