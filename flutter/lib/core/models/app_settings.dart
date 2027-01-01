import 'package:flutter/foundation.dart';

import '../config/app_build_config.dart';
import 'enums.dart';

@immutable
class AppSettings {
  AppSettings({
    this.appLanguage = '',
    this.chordsNotation = ChordsNotation.english,
    this.colorScheme = ColorSchemePreference.dark,
    this.pureBlackDarkTheme = false,
    this.chordsInstrument = ChordsInstrument.guitar,
    this.chordsDisplayStyle = ChordsDisplayStyle.chordsInline,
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
    this.autoscrollDoubleTapStart = true,
    this.autoscrollIndividualSpeed = false,
    this.mediaButtonBehaviour = MediaButtonBehaviour.scrollDownNextSong,
    this.customSongsOrdering = CustomSongsOrdering.sortByTitle,
    this.castScrollControl = CastScrollControl.shareScroll,
    this.homeScreen = HomeScreenPreference.topSongs,
    this.randomPlaylistSongs = false,
    this.randomFromOpenedPlaylist = true,
    this.restoreTransposition = true,
    this.playChordOnTap = true,
    this.openChordDiagramOnTap = true,
    this.keepScreenOn = true,
    this.trimWhitespaces = true,
    this.horizontalScroll = false,
    this.forceSharpNotes = false,
    this.editorShowPreview = true,
    this.editorKeepVersionHistory = true,
    this.editorAutosaveDrafts = false,
    this.showPreviewToolbar = true,
    this.songLyricsSearch = true,
    this.refreshCatalogOnStartup = kDefaultRefreshCatalogOnStartup,
    this.syncBackupAutomatically = true,
    this.autoBackupToLocalFolder = false,
    this.saveCustomSongsBackups = true,
    this.keepCustomSongsInSync = true,
    this.syncDriveOnStartup = true,
    this.lastDriveBackupTimestamp = 0,
    this.localBackupFolderUri,
    this.ratingPromptShown = false,
    this.ratingSongsOpenedCount = 0,
    List<String> ratingMilestones = const [],
    List<String> excludedLanguages = const [],
    List<String> customSongFolders = const [],
    List<PreviewTopBarAction> previewTopBarActions =
        PreviewTopBarAction.defaultActions,
  }) : ratingMilestones = List<String>.unmodifiable(ratingMilestones),
       excludedLanguages = List<String>.unmodifiable(excludedLanguages),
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
  final bool autoscrollDoubleTapStart;
  final bool autoscrollIndividualSpeed;
  final MediaButtonBehaviour mediaButtonBehaviour;
  final CustomSongsOrdering customSongsOrdering;
  final CastScrollControl castScrollControl;
  final HomeScreenPreference homeScreen;
  final bool randomPlaylistSongs;
  final bool randomFromOpenedPlaylist;
  final bool restoreTransposition;
  final bool playChordOnTap;
  final bool openChordDiagramOnTap;
  final bool keepScreenOn;
  final bool trimWhitespaces;
  final bool horizontalScroll;
  final bool forceSharpNotes;
  final bool editorShowPreview;
  final bool editorKeepVersionHistory;
  final bool editorAutosaveDrafts;
  final bool showPreviewToolbar;
  final bool songLyricsSearch;
  final bool refreshCatalogOnStartup;
  final bool syncBackupAutomatically;
  final bool autoBackupToLocalFolder;
  final bool saveCustomSongsBackups;
  final bool keepCustomSongsInSync;
  final bool syncDriveOnStartup;
  final int lastDriveBackupTimestamp;
  final String? localBackupFolderUri;
  final bool ratingPromptShown;
  final int ratingSongsOpenedCount;
  final List<String> ratingMilestones;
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
    bool? autoscrollDoubleTapStart,
    bool? autoscrollIndividualSpeed,
    MediaButtonBehaviour? mediaButtonBehaviour,
    CustomSongsOrdering? customSongsOrdering,
    CastScrollControl? castScrollControl,
    HomeScreenPreference? homeScreen,
    bool? randomPlaylistSongs,
    bool? randomFromOpenedPlaylist,
    bool? restoreTransposition,
    bool? playChordOnTap,
    bool? openChordDiagramOnTap,
    bool? keepScreenOn,
    bool? trimWhitespaces,
    bool? horizontalScroll,
    bool? forceSharpNotes,
    bool? editorShowPreview,
    bool? editorKeepVersionHistory,
    bool? editorAutosaveDrafts,
    bool? showPreviewToolbar,
    bool? songLyricsSearch,
    bool? refreshCatalogOnStartup,
    bool? syncBackupAutomatically,
    bool? autoBackupToLocalFolder,
    bool? saveCustomSongsBackups,
    bool? keepCustomSongsInSync,
    bool? syncDriveOnStartup,
    int? lastDriveBackupTimestamp,
    String? localBackupFolderUri,
    bool clearLocalBackupFolderUri = false,
    bool? ratingPromptShown,
    int? ratingSongsOpenedCount,
    List<String>? ratingMilestones,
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
      autoscrollDoubleTapStart:
          autoscrollDoubleTapStart ?? this.autoscrollDoubleTapStart,
      autoscrollIndividualSpeed:
          autoscrollIndividualSpeed ?? this.autoscrollIndividualSpeed,
      mediaButtonBehaviour: mediaButtonBehaviour ?? this.mediaButtonBehaviour,
      customSongsOrdering: customSongsOrdering ?? this.customSongsOrdering,
      castScrollControl: castScrollControl ?? this.castScrollControl,
      homeScreen: homeScreen ?? this.homeScreen,
      randomPlaylistSongs: randomPlaylistSongs ?? this.randomPlaylistSongs,
      randomFromOpenedPlaylist:
          randomFromOpenedPlaylist ?? this.randomFromOpenedPlaylist,
      restoreTransposition: restoreTransposition ?? this.restoreTransposition,
      playChordOnTap: playChordOnTap ?? this.playChordOnTap,
      openChordDiagramOnTap:
          openChordDiagramOnTap ?? this.openChordDiagramOnTap,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      trimWhitespaces: trimWhitespaces ?? this.trimWhitespaces,
      horizontalScroll: horizontalScroll ?? this.horizontalScroll,
      forceSharpNotes: forceSharpNotes ?? this.forceSharpNotes,
      editorShowPreview: editorShowPreview ?? this.editorShowPreview,
      editorKeepVersionHistory:
          editorKeepVersionHistory ?? this.editorKeepVersionHistory,
      editorAutosaveDrafts: editorAutosaveDrafts ?? this.editorAutosaveDrafts,
      showPreviewToolbar: showPreviewToolbar ?? this.showPreviewToolbar,
      songLyricsSearch: songLyricsSearch ?? this.songLyricsSearch,
      refreshCatalogOnStartup:
          refreshCatalogOnStartup ?? this.refreshCatalogOnStartup,
      syncBackupAutomatically:
          syncBackupAutomatically ?? this.syncBackupAutomatically,
      autoBackupToLocalFolder:
          autoBackupToLocalFolder ?? this.autoBackupToLocalFolder,
      saveCustomSongsBackups:
          saveCustomSongsBackups ?? this.saveCustomSongsBackups,
      keepCustomSongsInSync:
          keepCustomSongsInSync ?? this.keepCustomSongsInSync,
      syncDriveOnStartup: syncDriveOnStartup ?? this.syncDriveOnStartup,
      lastDriveBackupTimestamp:
          lastDriveBackupTimestamp ?? this.lastDriveBackupTimestamp,
      localBackupFolderUri: clearLocalBackupFolderUri
          ? null
          : (localBackupFolderUri ?? this.localBackupFolderUri),
      ratingPromptShown: ratingPromptShown ?? this.ratingPromptShown,
      ratingSongsOpenedCount:
          ratingSongsOpenedCount ?? this.ratingSongsOpenedCount,
      ratingMilestones: ratingMilestones ?? this.ratingMilestones,
      excludedLanguages: excludedLanguages ?? this.excludedLanguages,
      customSongFolders: customSongFolders ?? this.customSongFolders,
      previewTopBarActions: previewTopBarActions ?? this.previewTopBarActions,
    );
  }

  factory AppSettings.fromJson(Map<String, Object?> json) {
    final rawExcluded = json['excluded_languages'];
    final rawFolders = json['custom_song_folders'];
    final rawActions = json['preview_top_bar_actions'];
    final rawRatingMilestones = json['rating_milestones'];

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
      autoscrollDoubleTapStart:
          (json['autoscroll_double_tap_start'] as bool?) ?? true,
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
      randomPlaylistSongs:
          ((json['random_playlist_songs'] as bool?) ?? false) ||
          ((json['random_favourite_songs_only'] as bool?) ?? false),
      randomFromOpenedPlaylist:
          (json['random_from_opened_playlist'] as bool?) ?? true,
      restoreTransposition: (json['restore_transposition'] as bool?) ?? true,
      playChordOnTap: (json['play_chord_on_tap'] as bool?) ?? true,
      openChordDiagramOnTap:
          (json['open_chord_diagram_on_tap'] as bool?) ?? true,
      keepScreenOn: (json['keep_screen_on'] as bool?) ?? true,
      trimWhitespaces: (json['trim_whitespaces'] as bool?) ?? true,
      horizontalScroll: (json['horizontal_scroll'] as bool?) ?? false,
      forceSharpNotes: (json['force_sharp_notes'] as bool?) ?? false,
      editorShowPreview: (json['editor_show_preview'] as bool?) ?? true,
      editorKeepVersionHistory:
          (json['editor_keep_version_history'] as bool?) ?? true,
      editorAutosaveDrafts: (json['editor_autosave_drafts'] as bool?) ?? false,
      showPreviewToolbar: (json['show_preview_toolbar'] as bool?) ?? true,
      songLyricsSearch: (json['song_lyrics_search'] as bool?) ?? true,
      refreshCatalogOnStartup:
          (json['refresh_catalog_on_startup'] as bool?) ??
          kDefaultRefreshCatalogOnStartup,
      syncBackupAutomatically:
          (json['sync_backup_automatically'] as bool?) ?? true,
      autoBackupToLocalFolder:
          (json['auto_backup_to_local_folder'] as bool?) ??
          ((json['sync_backup_automatically'] as bool? ?? false) &&
              json['local_backup_folder_uri'] is String &&
              (json['local_backup_folder_uri']! as String).isNotEmpty),
      saveCustomSongsBackups:
          (json['save_custom_songs_backups'] as bool?) ?? true,
      keepCustomSongsInSync:
          (json['keep_custom_songs_in_sync'] as bool?) ?? true,
      syncDriveOnStartup:
          (json['sync_drive_on_startup'] as bool?) ?? true,
      lastDriveBackupTimestamp:
          (json['last_drive_backup_timestamp'] as num?)?.toInt() ?? 0,
      localBackupFolderUri: json['local_backup_folder_uri'] as String?,
      ratingPromptShown: (json['rating_prompt_shown'] as bool?) ?? false,
      ratingSongsOpenedCount:
          (json['rating_songs_opened_count'] as num?)?.toInt() ?? 0,
      ratingMilestones: rawRatingMilestones is List
          ? rawRatingMilestones.map((e) => e.toString()).toList(growable: false)
          : const [],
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
    'autoscroll_double_tap_start': autoscrollDoubleTapStart,
    'autoscroll_individual_speed': autoscrollIndividualSpeed,
    'media_button_behaviour_id': mediaButtonBehaviour.id,
    'custom_songs_ordering_id': customSongsOrdering.id,
    'cast_scroll_control_id': castScrollControl.id,
    'home_screen_id': homeScreen.id,
    'random_playlist_songs': randomPlaylistSongs,
    'random_from_opened_playlist': randomFromOpenedPlaylist,
    'restore_transposition': restoreTransposition,
    'play_chord_on_tap': playChordOnTap,
    'open_chord_diagram_on_tap': openChordDiagramOnTap,
    'keep_screen_on': keepScreenOn,
    'trim_whitespaces': trimWhitespaces,
    'horizontal_scroll': horizontalScroll,
    'force_sharp_notes': forceSharpNotes,
    'editor_show_preview': editorShowPreview,
    'editor_keep_version_history': editorKeepVersionHistory,
    'editor_autosave_drafts': editorAutosaveDrafts,
    'show_preview_toolbar': showPreviewToolbar,
    'song_lyrics_search': songLyricsSearch,
    'refresh_catalog_on_startup': refreshCatalogOnStartup,
    'sync_backup_automatically': syncBackupAutomatically,
    'auto_backup_to_local_folder': autoBackupToLocalFolder,
    'save_custom_songs_backups': saveCustomSongsBackups,
    'keep_custom_songs_in_sync': keepCustomSongsInSync,
    'sync_drive_on_startup': syncDriveOnStartup,
    'last_drive_backup_timestamp': lastDriveBackupTimestamp,
    'local_backup_folder_uri': localBackupFolderUri,
    'rating_prompt_shown': ratingPromptShown,
    'rating_songs_opened_count': ratingSongsOpenedCount,
    'rating_milestones': ratingMilestones,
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
          autoscrollDoubleTapStart == other.autoscrollDoubleTapStart &&
          autoscrollIndividualSpeed == other.autoscrollIndividualSpeed &&
          mediaButtonBehaviour == other.mediaButtonBehaviour &&
          customSongsOrdering == other.customSongsOrdering &&
          castScrollControl == other.castScrollControl &&
          homeScreen == other.homeScreen &&
          randomPlaylistSongs == other.randomPlaylistSongs &&
          randomFromOpenedPlaylist == other.randomFromOpenedPlaylist &&
          restoreTransposition == other.restoreTransposition &&
          playChordOnTap == other.playChordOnTap &&
          openChordDiagramOnTap == other.openChordDiagramOnTap &&
          keepScreenOn == other.keepScreenOn &&
          trimWhitespaces == other.trimWhitespaces &&
          horizontalScroll == other.horizontalScroll &&
          forceSharpNotes == other.forceSharpNotes &&
          editorShowPreview == other.editorShowPreview &&
          editorKeepVersionHistory == other.editorKeepVersionHistory &&
          editorAutosaveDrafts == other.editorAutosaveDrafts &&
          showPreviewToolbar == other.showPreviewToolbar &&
          songLyricsSearch == other.songLyricsSearch &&
          refreshCatalogOnStartup == other.refreshCatalogOnStartup &&
          syncBackupAutomatically == other.syncBackupAutomatically &&
          autoBackupToLocalFolder == other.autoBackupToLocalFolder &&
          saveCustomSongsBackups == other.saveCustomSongsBackups &&
          keepCustomSongsInSync == other.keepCustomSongsInSync &&
          syncDriveOnStartup == other.syncDriveOnStartup &&
          lastDriveBackupTimestamp == other.lastDriveBackupTimestamp &&
          localBackupFolderUri == other.localBackupFolderUri &&
          ratingPromptShown == other.ratingPromptShown &&
          ratingSongsOpenedCount == other.ratingSongsOpenedCount &&
          listEquals(ratingMilestones, other.ratingMilestones) &&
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
    autoscrollDoubleTapStart,
    autoscrollIndividualSpeed,
    mediaButtonBehaviour,
    customSongsOrdering,
    castScrollControl,
    homeScreen,
    randomPlaylistSongs,
    randomFromOpenedPlaylist,
    restoreTransposition,
    playChordOnTap,
    openChordDiagramOnTap,
    keepScreenOn,
    trimWhitespaces,
    horizontalScroll,
    forceSharpNotes,
    editorShowPreview,
    editorKeepVersionHistory,
    editorAutosaveDrafts,
    showPreviewToolbar,
    songLyricsSearch,
    refreshCatalogOnStartup,
    syncBackupAutomatically,
    autoBackupToLocalFolder,
    saveCustomSongsBackups,
    keepCustomSongsInSync,
    syncDriveOnStartup,
    lastDriveBackupTimestamp,
    localBackupFolderUri,
    ratingPromptShown,
    ratingSongsOpenedCount,
  ]);
}
