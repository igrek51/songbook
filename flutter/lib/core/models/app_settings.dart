import 'package:flutter/foundation.dart';

import 'enums.dart';

@immutable
class AppSettings {
  AppSettings({
    this.appLanguage = '',
    this.chordsNotation = ChordsNotation.english,
    this.colorScheme = ColorSchemePreference.dark,
    this.pureBlackDarkTheme = false,
    this.chordsInstrument = ChordsInstrument.guitar,
    this.chordsDisplayStyle = ChordsDisplayStyle.chordsAbove,
    this.chordDiagramStyle = ChordDiagramStyle.horizontal,
    this.fontFamily = FontFamilyPreference.sans,
    this.editorFontFamily = FontFamilyPreference.monospace,
    this.fontSize = 20.0,
    this.autoscrollSpeed = 0.200,
    this.autoscrollSpeedAutoAdjustment = true,
    this.autoscrollSpeedVolumeKeys = true,
    this.autoscrollAutostart = false,
    this.autoscrollForwardNextSong = false,
    this.autoscrollShowEyeFocus = true,
    this.autoscrollIndividualSpeed = false,
    this.mediaButtonBehaviour = MediaButtonBehaviour.scrollDownNextSong,
    this.customSongsOrdering = CustomSongsOrdering.sortByTitle,
    this.castScrollControl = CastScrollControl.shareScroll,
    this.homeScreen = HomeScreenPreference.topSongs,
    this.randomFavouriteSongsOnly = false,
    this.randomPlaylistSongs = false,
    this.restoreTransposition = true,
    this.playChordOnTap = true,
    this.openChordDiagramOnTap = true,
    this.keepScreenOn = true,
    this.trimWhitespaces = true,
    this.horizontalScroll = false,
    this.forceSharpNotes = false,
    this.songLyricsSearch = true,
    this.swipeToRandomizeAgain = true,
    this.syncBackupAutomatically = false,
    this.autoBackupToLocalFolder = false,
    this.saveCustomSongsBackups = true,
    this.keepCustomSongsInSync = false,
    this.lastDriveBackupTimestamp = 0,
    this.localBackupFolderUri,
    List<String> excludedLanguages = const [],
    List<String> customSongFolders = const [],
    List<PreviewTopBarAction> previewTopBarActions =
        PreviewTopBarAction.defaultActions,
  }) : excludedLanguages = List<String>.unmodifiable(excludedLanguages),
       customSongFolders = List<String>.unmodifiable(customSongFolders),
       previewTopBarActions = List<PreviewTopBarAction>.unmodifiable(
         previewTopBarActions,
       );

  final String appLanguage;
  final ChordsNotation chordsNotation;
  final ColorSchemePreference colorScheme;
  final bool pureBlackDarkTheme;
  final ChordsInstrument chordsInstrument;
  final ChordsDisplayStyle chordsDisplayStyle;
  final ChordDiagramStyle chordDiagramStyle;
  final FontFamilyPreference fontFamily;
  final FontFamilyPreference editorFontFamily;
  final double fontSize;
  final double autoscrollSpeed;
  final bool autoscrollSpeedAutoAdjustment;
  final bool autoscrollSpeedVolumeKeys;
  final bool autoscrollAutostart;
  final bool autoscrollForwardNextSong;
  final bool autoscrollShowEyeFocus;
  final bool autoscrollIndividualSpeed;
  final MediaButtonBehaviour mediaButtonBehaviour;
  final CustomSongsOrdering customSongsOrdering;
  final CastScrollControl castScrollControl;
  final HomeScreenPreference homeScreen;
  final bool randomFavouriteSongsOnly;
  final bool randomPlaylistSongs;
  final bool restoreTransposition;
  final bool playChordOnTap;
  final bool openChordDiagramOnTap;
  final bool keepScreenOn;
  final bool trimWhitespaces;
  final bool horizontalScroll;
  final bool forceSharpNotes;
  final bool songLyricsSearch;
  final bool swipeToRandomizeAgain;
  final bool syncBackupAutomatically;
  final bool autoBackupToLocalFolder;
  final bool saveCustomSongsBackups;
  final bool keepCustomSongsInSync;
  final int lastDriveBackupTimestamp;
  final String? localBackupFolderUri;
  final List<String> excludedLanguages;
  final List<String> customSongFolders;
  final List<PreviewTopBarAction> previewTopBarActions;

  AppSettings copyWith({
    String? appLanguage,
    ChordsNotation? chordsNotation,
    ColorSchemePreference? colorScheme,
    bool? pureBlackDarkTheme,
    ChordsInstrument? chordsInstrument,
    ChordsDisplayStyle? chordsDisplayStyle,
    ChordDiagramStyle? chordDiagramStyle,
    FontFamilyPreference? fontFamily,
    FontFamilyPreference? editorFontFamily,
    double? fontSize,
    double? autoscrollSpeed,
    bool? autoscrollSpeedAutoAdjustment,
    bool? autoscrollSpeedVolumeKeys,
    bool? autoscrollAutostart,
    bool? autoscrollForwardNextSong,
    bool? autoscrollShowEyeFocus,
    bool? autoscrollIndividualSpeed,
    MediaButtonBehaviour? mediaButtonBehaviour,
    CustomSongsOrdering? customSongsOrdering,
    CastScrollControl? castScrollControl,
    HomeScreenPreference? homeScreen,
    bool? randomFavouriteSongsOnly,
    bool? randomPlaylistSongs,
    bool? restoreTransposition,
    bool? playChordOnTap,
    bool? openChordDiagramOnTap,
    bool? keepScreenOn,
    bool? trimWhitespaces,
    bool? horizontalScroll,
    bool? forceSharpNotes,
    bool? songLyricsSearch,
    bool? swipeToRandomizeAgain,
    bool? syncBackupAutomatically,
    bool? autoBackupToLocalFolder,
    bool? saveCustomSongsBackups,
    bool? keepCustomSongsInSync,
    int? lastDriveBackupTimestamp,
    String? localBackupFolderUri,
    bool clearLocalBackupFolderUri = false,
    List<String>? excludedLanguages,
    List<String>? customSongFolders,
    List<PreviewTopBarAction>? previewTopBarActions,
  }) {
    return AppSettings(
      appLanguage: appLanguage ?? this.appLanguage,
      chordsNotation: chordsNotation ?? this.chordsNotation,
      colorScheme: colorScheme ?? this.colorScheme,
      pureBlackDarkTheme: pureBlackDarkTheme ?? this.pureBlackDarkTheme,
      chordsInstrument: chordsInstrument ?? this.chordsInstrument,
      chordsDisplayStyle: chordsDisplayStyle ?? this.chordsDisplayStyle,
      chordDiagramStyle: chordDiagramStyle ?? this.chordDiagramStyle,
      fontFamily: fontFamily ?? this.fontFamily,
      editorFontFamily: editorFontFamily ?? this.editorFontFamily,
      fontSize: fontSize ?? this.fontSize,
      autoscrollSpeed: autoscrollSpeed ?? this.autoscrollSpeed,
      autoscrollSpeedAutoAdjustment:
          autoscrollSpeedAutoAdjustment ?? this.autoscrollSpeedAutoAdjustment,
      autoscrollSpeedVolumeKeys:
          autoscrollSpeedVolumeKeys ?? this.autoscrollSpeedVolumeKeys,
      autoscrollAutostart: autoscrollAutostart ?? this.autoscrollAutostart,
      autoscrollForwardNextSong:
          autoscrollForwardNextSong ?? this.autoscrollForwardNextSong,
      autoscrollShowEyeFocus:
          autoscrollShowEyeFocus ?? this.autoscrollShowEyeFocus,
      autoscrollIndividualSpeed:
          autoscrollIndividualSpeed ?? this.autoscrollIndividualSpeed,
      mediaButtonBehaviour: mediaButtonBehaviour ?? this.mediaButtonBehaviour,
      customSongsOrdering: customSongsOrdering ?? this.customSongsOrdering,
      castScrollControl: castScrollControl ?? this.castScrollControl,
      homeScreen: homeScreen ?? this.homeScreen,
      randomFavouriteSongsOnly:
          randomFavouriteSongsOnly ?? this.randomFavouriteSongsOnly,
      randomPlaylistSongs: randomPlaylistSongs ?? this.randomPlaylistSongs,
      restoreTransposition: restoreTransposition ?? this.restoreTransposition,
      playChordOnTap: playChordOnTap ?? this.playChordOnTap,
      openChordDiagramOnTap:
          openChordDiagramOnTap ?? this.openChordDiagramOnTap,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      trimWhitespaces: trimWhitespaces ?? this.trimWhitespaces,
      horizontalScroll: horizontalScroll ?? this.horizontalScroll,
      forceSharpNotes: forceSharpNotes ?? this.forceSharpNotes,
      songLyricsSearch: songLyricsSearch ?? this.songLyricsSearch,
      swipeToRandomizeAgain:
          swipeToRandomizeAgain ?? this.swipeToRandomizeAgain,
      syncBackupAutomatically:
          syncBackupAutomatically ?? this.syncBackupAutomatically,
      autoBackupToLocalFolder:
          autoBackupToLocalFolder ?? this.autoBackupToLocalFolder,
      saveCustomSongsBackups:
          saveCustomSongsBackups ?? this.saveCustomSongsBackups,
      keepCustomSongsInSync:
          keepCustomSongsInSync ?? this.keepCustomSongsInSync,
      lastDriveBackupTimestamp:
          lastDriveBackupTimestamp ?? this.lastDriveBackupTimestamp,
      localBackupFolderUri: clearLocalBackupFolderUri
          ? null
          : (localBackupFolderUri ?? this.localBackupFolderUri),
      excludedLanguages: excludedLanguages ?? this.excludedLanguages,
      customSongFolders: customSongFolders ?? this.customSongFolders,
      previewTopBarActions: previewTopBarActions ?? this.previewTopBarActions,
    );
  }

  factory AppSettings.fromJson(Map<String, Object?> json) {
    final rawExcluded = json['excluded_languages'];
    final rawFolders = json['custom_song_folders'];
    final rawActions = json['preview_top_bar_actions'];

    final parsedActions = rawActions is List
        ? rawActions
              .map((e) => PreviewTopBarAction.fromId(e?.toString()))
              .whereType<PreviewTopBarAction>()
              .toSet()
              .toList(growable: false)
        : PreviewTopBarAction.defaultActions;

    return AppSettings(
      appLanguage: (json['app_language'] as String?) ?? '',
      chordsNotation:
          ChordsNotation.fromId((json['chords_notation_id'] as num?)?.toInt()) ??
          ChordsNotation.english,
      colorScheme: ColorSchemePreference.fromId(
        (json['color_scheme_id'] as num?)?.toInt(),
      ),
      pureBlackDarkTheme: (json['pure_black_dark_theme'] as bool?) ?? false,
      chordsInstrument: ChordsInstrument.fromId(
        (json['chords_instrument_id'] as num?)?.toInt(),
      ),
      chordsDisplayStyle: ChordsDisplayStyle.fromId(
        (json['chords_display_style_id'] as num?)?.toInt(),
      ),
      chordDiagramStyle: ChordDiagramStyle.fromId(
        (json['chord_diagram_style_id'] as num?)?.toInt(),
      ),
      fontFamily: FontFamilyPreference.fromId(json['font_family'] as String?),
      editorFontFamily: FontFamilyPreference.fromId(
        (json['editor_font_family'] as String?) ??
            FontFamilyPreference.monospace.id,
      ),
      fontSize: (json['font_size'] as num?)?.toDouble() ?? 20.0,
      autoscrollSpeed: (json['autoscroll_speed'] as num?)?.toDouble() ?? 0.200,
      autoscrollSpeedAutoAdjustment:
          (json['autoscroll_speed_auto_adjustment'] as bool?) ?? true,
      autoscrollSpeedVolumeKeys:
          (json['autoscroll_speed_volume_keys'] as bool?) ?? true,
      autoscrollAutostart: (json['autoscroll_autostart'] as bool?) ?? false,
      autoscrollForwardNextSong:
          (json['autoscroll_forward_next_song'] as bool?) ?? false,
      autoscrollShowEyeFocus:
          (json['autoscroll_show_eye_focus'] as bool?) ?? true,
      autoscrollIndividualSpeed:
          (json['autoscroll_individual_speed'] as bool?) ?? false,
      mediaButtonBehaviour: MediaButtonBehaviour.fromId(
        (json['media_button_behaviour_id'] as num?)?.toInt(),
      ),
      customSongsOrdering: CustomSongsOrdering.fromId(
        (json['custom_songs_ordering_id'] as num?)?.toInt(),
      ),
      castScrollControl: CastScrollControl.fromId(
        (json['cast_scroll_control_id'] as num?)?.toInt(),
      ),
      homeScreen: HomeScreenPreference.fromId(
        (json['home_screen_id'] as num?)?.toInt(),
      ),
      randomFavouriteSongsOnly:
          (json['random_favourite_songs_only'] as bool?) ?? false,
      randomPlaylistSongs: (json['random_playlist_songs'] as bool?) ?? false,
      restoreTransposition: (json['restore_transposition'] as bool?) ?? true,
      playChordOnTap: (json['play_chord_on_tap'] as bool?) ?? true,
      openChordDiagramOnTap:
          (json['open_chord_diagram_on_tap'] as bool?) ?? true,
      keepScreenOn: (json['keep_screen_on'] as bool?) ?? true,
      trimWhitespaces: (json['trim_whitespaces'] as bool?) ?? true,
      horizontalScroll: (json['horizontal_scroll'] as bool?) ?? false,
      forceSharpNotes: (json['force_sharp_notes'] as bool?) ?? false,
      songLyricsSearch: (json['song_lyrics_search'] as bool?) ?? true,
      swipeToRandomizeAgain:
          (json['swipe_to_randomize_again'] as bool?) ?? true,
      syncBackupAutomatically:
          (json['sync_backup_automatically'] as bool?) ?? false,
      autoBackupToLocalFolder:
          (json['auto_backup_to_local_folder'] as bool?) ??
          ((json['sync_backup_automatically'] as bool? ?? false) &&
              json['local_backup_folder_uri'] is String &&
              (json['local_backup_folder_uri']! as String).isNotEmpty),
      saveCustomSongsBackups:
          (json['save_custom_songs_backups'] as bool?) ?? true,
      keepCustomSongsInSync:
          (json['keep_custom_songs_in_sync'] as bool?) ?? false,
      lastDriveBackupTimestamp:
          (json['last_drive_backup_timestamp'] as num?)?.toInt() ?? 0,
      localBackupFolderUri: json['local_backup_folder_uri'] as String?,
      excludedLanguages: rawExcluded is List
          ? rawExcluded.map((e) => e.toString()).toList(growable: false)
          : const [],
      customSongFolders: rawFolders is List
          ? rawFolders.map((e) => e.toString()).toList(growable: false)
          : const [],
      previewTopBarActions: parsedActions,
    );
  }

  Map<String, Object?> toJson() => {
    'app_language': appLanguage,
    'chords_notation_id': chordsNotation.id,
    'color_scheme_id': colorScheme.id,
    'pure_black_dark_theme': pureBlackDarkTheme,
    'chords_instrument_id': chordsInstrument.id,
    'chords_display_style_id': chordsDisplayStyle.id,
    'chord_diagram_style_id': chordDiagramStyle.id,
    'font_family': fontFamily.id,
    'editor_font_family': editorFontFamily.id,
    'font_size': fontSize,
    'autoscroll_speed': autoscrollSpeed,
    'autoscroll_speed_auto_adjustment': autoscrollSpeedAutoAdjustment,
    'autoscroll_speed_volume_keys': autoscrollSpeedVolumeKeys,
    'autoscroll_autostart': autoscrollAutostart,
    'autoscroll_forward_next_song': autoscrollForwardNextSong,
    'autoscroll_show_eye_focus': autoscrollShowEyeFocus,
    'autoscroll_individual_speed': autoscrollIndividualSpeed,
    'media_button_behaviour_id': mediaButtonBehaviour.id,
    'custom_songs_ordering_id': customSongsOrdering.id,
    'cast_scroll_control_id': castScrollControl.id,
    'home_screen_id': homeScreen.id,
    'random_favourite_songs_only': randomFavouriteSongsOnly,
    'random_playlist_songs': randomPlaylistSongs,
    'restore_transposition': restoreTransposition,
    'play_chord_on_tap': playChordOnTap,
    'open_chord_diagram_on_tap': openChordDiagramOnTap,
    'keep_screen_on': keepScreenOn,
    'trim_whitespaces': trimWhitespaces,
    'horizontal_scroll': horizontalScroll,
    'force_sharp_notes': forceSharpNotes,
    'song_lyrics_search': songLyricsSearch,
    'swipe_to_randomize_again': swipeToRandomizeAgain,
    'sync_backup_automatically': syncBackupAutomatically,
    'auto_backup_to_local_folder': autoBackupToLocalFolder,
    'save_custom_songs_backups': saveCustomSongsBackups,
    'keep_custom_songs_in_sync': keepCustomSongsInSync,
    'last_drive_backup_timestamp': lastDriveBackupTimestamp,
    'local_backup_folder_uri': localBackupFolderUri,
    'excluded_languages': excludedLanguages,
    'custom_song_folders': customSongFolders,
    'preview_top_bar_actions': [
      for (final action in previewTopBarActions) action.id,
    ],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettings &&
          appLanguage == other.appLanguage &&
          chordsNotation == other.chordsNotation &&
          colorScheme == other.colorScheme &&
          pureBlackDarkTheme == other.pureBlackDarkTheme &&
          chordsInstrument == other.chordsInstrument &&
          chordsDisplayStyle == other.chordsDisplayStyle &&
          chordDiagramStyle == other.chordDiagramStyle &&
          fontFamily == other.fontFamily &&
          editorFontFamily == other.editorFontFamily &&
          fontSize == other.fontSize &&
          autoscrollSpeed == other.autoscrollSpeed &&
          autoscrollSpeedAutoAdjustment ==
              other.autoscrollSpeedAutoAdjustment &&
          autoscrollSpeedVolumeKeys == other.autoscrollSpeedVolumeKeys &&
          autoscrollAutostart == other.autoscrollAutostart &&
          autoscrollForwardNextSong == other.autoscrollForwardNextSong &&
          autoscrollShowEyeFocus == other.autoscrollShowEyeFocus &&
          autoscrollIndividualSpeed == other.autoscrollIndividualSpeed &&
          mediaButtonBehaviour == other.mediaButtonBehaviour &&
          customSongsOrdering == other.customSongsOrdering &&
          castScrollControl == other.castScrollControl &&
          homeScreen == other.homeScreen &&
          randomFavouriteSongsOnly == other.randomFavouriteSongsOnly &&
          randomPlaylistSongs == other.randomPlaylistSongs &&
          restoreTransposition == other.restoreTransposition &&
          playChordOnTap == other.playChordOnTap &&
          openChordDiagramOnTap == other.openChordDiagramOnTap &&
          keepScreenOn == other.keepScreenOn &&
          trimWhitespaces == other.trimWhitespaces &&
          horizontalScroll == other.horizontalScroll &&
          forceSharpNotes == other.forceSharpNotes &&
          songLyricsSearch == other.songLyricsSearch &&
          swipeToRandomizeAgain == other.swipeToRandomizeAgain &&
          syncBackupAutomatically == other.syncBackupAutomatically &&
          autoBackupToLocalFolder == other.autoBackupToLocalFolder &&
          saveCustomSongsBackups == other.saveCustomSongsBackups &&
          keepCustomSongsInSync == other.keepCustomSongsInSync &&
          lastDriveBackupTimestamp == other.lastDriveBackupTimestamp &&
          localBackupFolderUri == other.localBackupFolderUri &&
          listEquals(excludedLanguages, other.excludedLanguages) &&
          listEquals(customSongFolders, other.customSongFolders) &&
          listEquals(previewTopBarActions, other.previewTopBarActions);

  @override
  int get hashCode => Object.hashAll([
    appLanguage,
    chordsNotation,
    colorScheme,
    pureBlackDarkTheme,
    chordsInstrument,
    chordsDisplayStyle,
    chordDiagramStyle,
    fontFamily,
    editorFontFamily,
    fontSize,
    autoscrollSpeed,
    autoscrollSpeedAutoAdjustment,
    autoscrollSpeedVolumeKeys,
    autoscrollAutostart,
    autoscrollForwardNextSong,
    autoscrollShowEyeFocus,
    autoscrollIndividualSpeed,
    mediaButtonBehaviour,
    customSongsOrdering,
    castScrollControl,
    homeScreen,
    randomFavouriteSongsOnly,
    randomPlaylistSongs,
    restoreTransposition,
    playChordOnTap,
    openChordDiagramOnTap,
    keepScreenOn,
    trimWhitespaces,
    horizontalScroll,
    forceSharpNotes,
    songLyricsSearch,
    swipeToRandomizeAgain,
    syncBackupAutomatically,
    autoBackupToLocalFolder,
    saveCustomSongsBackups,
    keepCustomSongsInSync,
    lastDriveBackupTimestamp,
    localBackupFolderUri,
  ]);
}
