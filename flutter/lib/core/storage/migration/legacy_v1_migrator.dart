import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/models.dart';
import '../user_data_store.dart';
import 'legacy_backup_codec.dart';

/// Metadata + raw JSON content of a single Android v1 rolling daily backup
/// (`backup/customsongs/YYYY-MM-DD-customsongs.json`).
@immutable
class LegacyDailyBackupInfo {
  const LegacyDailyBackupInfo({
    required this.filename,
    required this.dateLabel,
    required this.content,
    required this.songCount,
    required this.sourcePath,
  });

  final String filename;
  final String dateLabel;
  final String content;
  final int songCount;
  final String sourcePath;
}

/// Read-only snapshot of all legacy Android v1 files discovered on device.
@immutable
class LegacyV1ScanResult {
  LegacyV1ScanResult({
    Map<String, String> filesByName = const {},
    Map<String, String> rawFilesForExport = const {},
    List<LegacyDailyBackupInfo> dailyCustomSongBackups = const [],
    List<String> scannedDirectories = const [],
  }) : filesByName = Map<String, String>.unmodifiable(filesByName),
       rawFilesForExport = Map<String, String>.unmodifiable(rawFilesForExport),
       dailyCustomSongBackups = List<LegacyDailyBackupInfo>.unmodifiable(
         dailyCustomSongBackups,
       ),
       scannedDirectories = List<String>.unmodifiable(scannedDirectories);

  static final LegacyV1ScanResult empty = LegacyV1ScanResult();

  final Map<String, String> filesByName;
  final Map<String, String> rawFilesForExport;
  final List<LegacyDailyBackupInfo> dailyCustomSongBackups;
  final List<String> scannedDirectories;

  bool get hasAnyData =>
      filesByName.isNotEmpty || dailyCustomSongBackups.isNotEmpty;
}

/// Packages untouched raw legacy v1 files into a portable ZIP archive so users
/// can extract or share their exact original files from private app storage.
Uint8List buildLegacyV1RawZip(Map<String, String> rawFiles) {
  final archive = Archive();
  final sortedKeys = rawFiles.keys.toList()..sort();
  for (final path in sortedKeys) {
    final bytes = utf8.encode(rawFiles[path]!);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }
  final encoded = ZipEncoder().encode(archive);
  return Uint8List.fromList(encoded);
}

@immutable
class LegacyMigrationReport {
  LegacyMigrationReport({
    required this.customSongsCount,
    required this.favouritesCount,
    required this.playlistsCount,
    required this.historyCount,
    required this.tweaksCount,
    required this.excludedLanguagesCount,
    required this.skippedUnlockedCount,
    required this.migratedDeviceId,
    this.customSongsSuspiciouslyEmpty = false,
    List<String> warnings = const [],
  }) : warnings = List<String>.unmodifiable(warnings);

  final int customSongsCount;
  final int favouritesCount;
  final int playlistsCount;
  final int historyCount;
  final int tweaksCount;
  final int excludedLanguagesCount;
  final int skippedUnlockedCount;
  final bool migratedDeviceId;
  final bool customSongsSuspiciouslyEmpty;
  final List<String> warnings;
}

@immutable
class LegacyMigrationResult {
  const LegacyMigrationResult({
    required this.snapshot,
    required this.report,
    this.migratedDeviceId,
  });

  final UserDataSnapshot snapshot;
  final LegacyMigrationReport report;
  final String? migratedDeviceId;
}

/// Pure-Dart migrator from Android Songbook v1 internal JSON files, `.bak`
/// composite backups, or bulk `customsongs.json` exports into v2 models.
class LegacyV1Migrator {
  LegacyV1Migrator({LegacyBackupCodec? backupCodec, Uuid? uuid})
    : _backupCodec = backupCodec ?? LegacyBackupCodec(),
      _uuid = uuid ?? const Uuid();

  final LegacyBackupCodec _backupCodec;
  final Uuid _uuid;

  static const List<String> knownFilenames = [
    'customsongs.1.json',
    'favourites.1.json',
    'playlist.1.json',
    'history.1.json',
    'transpose.1.json',
    'songtweak.1.json',
    'preferences.1.json',
    'exclusion.2.json',
    'device.1.json',
    'unlocked.1.json',
  ];

  /// Migrates from an Android v1 composite backup file (`songbook-backup*.bak`),
  /// optionally combined with an external `device.1.json` content.
  LegacyMigrationResult migrateFromCompositeBackup(
    String compositeBackupJson, {
    String? deviceFileJson,
  }) {
    final files = _backupCodec.decodeCompositeBackup(compositeBackupJson);
    if (deviceFileJson != null && deviceFileJson.trim().isNotEmpty) {
      files['device.1.json'] = deviceFileJson;
    }
    return migrateFromFiles(files);
  }

  /// Parses a plain Android v1 `customsongs.json` bulk export.
  List<CustomSong> parseCustomSongsExport(String rawJson) {
    final warnings = <String>[];
    final (songs, _) = _parseCustomSongsFile(rawJson, warnings);
    return songs;
  }

  /// Migrates from a map of legacy filenames (including optional `*.write.bak`
  /// and `*.bak` mirrors used by Android v1 `AbstractJsonDao`, plus optional
  /// 14-day rolling `backup/customsongs/*-customsongs.json` fallback snapshots).
  LegacyMigrationResult migrateFromFiles(
    Map<String, String> filesByName, {
    List<LegacyDailyBackupInfo> dailyCustomSongBackups = const [],
  }) {
    final warnings = <String>[];

    String? readSlot(String filename) {
      final primary = filesByName[filename];
      if (primary != null && primary.trim().isNotEmpty) {
        try {
          jsonDecode(primary);
          return primary;
        } catch (_) {
          // Primary file was truncated/corrupted mid-write; fall back to backups.
        }
      }
      final writeBak = filesByName['$filename.write.bak'];
      if (writeBak != null && writeBak.trim().isNotEmpty) {
        try {
          jsonDecode(writeBak);
          warnings.add('Recovered $filename from .write.bak mirror');
          return writeBak;
        } catch (_) {}
      }
      final bak = filesByName['$filename.bak'];
      if (bak != null && bak.trim().isNotEmpty) {
        try {
          jsonDecode(bak);
          warnings.add('Recovered $filename from .bak backup');
          return bak;
        } catch (_) {}
      }
      return null;
    }

    T runIsolated<T>(String slotName, T fallback, T Function() fn) {
      try {
        return fn();
      } catch (e) {
        warnings.add('Skipped $slotName due to unexpected error: $e');
        return fallback;
      }
    }

    // 1. Custom songs & CrossTrack sync state
    var customSongs = <CustomSong>[];
    var crossTrackSyncState = CrossTrackSyncState();
    final rawCustomCandidates = [
      filesByName['customsongs.1.json'],
      filesByName['customsongs.1.json.write.bak'],
      filesByName['customsongs.1.json.bak'],
    ];
    final hasNonEmptyCustomSource = rawCustomCandidates.any(
      (raw) => raw != null && raw.trim().length > 50,
    );
    final customRaw = readSlot('customsongs.1.json');
    if (customRaw != null) {
      final parsed = runIsolated<(List<CustomSong>, CrossTrackSyncState)>(
        'customsongs.1.json',
        (const [], CrossTrackSyncState()),
        () => _parseCustomSongsFile(customRaw, warnings),
      );
      customSongs = parsed.$1;
      crossTrackSyncState = parsed.$2;
    }

    // Fallback to newest valid v1 daily backup if primary/mirrors yielded 0 songs.
    if (customSongs.isEmpty && dailyCustomSongBackups.isNotEmpty) {
      for (final backup in dailyCustomSongBackups) {
        final parsed = runIsolated<(List<CustomSong>, CrossTrackSyncState)>(
          backup.filename,
          (const [], CrossTrackSyncState()),
          () => _parseCustomSongsFile(backup.content, warnings),
        );
        if (parsed.$1.isNotEmpty) {
          customSongs = parsed.$1;
          if (crossTrackSyncState.localIdToRemoteMap.isEmpty) {
            crossTrackSyncState = parsed.$2;
          }
          warnings.add(
            'Recovered ${customSongs.length} custom song(s) from daily v1 backup ${backup.filename}',
          );
          break;
        }
      }
    }

    final customSongsSuspiciouslyEmpty =
        hasNonEmptyCustomSource &&
        customSongs.isEmpty &&
        rawCustomCandidates.any((raw) {
          if (raw == null) return false;
          final trimmed = raw.trim();
          if (trimmed.length <= 50) return false;
          // Exclude valid empty `{"songs":[]}` files.
          try {
            final obj = jsonDecode(trimmed);
            if (obj is Map && obj['songs'] is List && (obj['songs'] as List).isEmpty) {
              return false;
            }
          } catch (_) {
            return true;
          }
          return true;
        });

    // 2. Favourites
    final favourites = runIsolated<List<SongRef>>(
      'favourites.1.json',
      const [],
      () => _parseFavourites(readSlot('favourites.1.json'), warnings),
    );

    // 3. Playlists
    final playlists = runIsolated<List<Playlist>>(
      'playlist.1.json',
      const [],
      () => _parsePlaylists(readSlot('playlist.1.json'), warnings),
    );

    // 4. Open history (max 50, newest first)
    final history = runIsolated<List<HistoryEntry>>(
      'history.1.json',
      const [],
      () => _parseHistory(readSlot('history.1.json'), warnings),
    );

    // 5. Transpositions + per-song autoscroll speed tweaks (merged by SongRef)
    final tweaks = runIsolated<List<SongTweak>>(
      'tweaks',
      const [],
      () => _parseMergedTweaks(
        readSlot('transpose.1.json'),
        readSlot('songtweak.1.json'),
        warnings,
      ),
    );

    // 6. Language exclusions
    final excludedLanguages = runIsolated<List<String>>(
      'exclusion.2.json',
      const [],
      () => _parseExclusions(readSlot('exclusion.2.json'), warnings),
    );

    // 7. Preferences + fallback deviceId
    final (settings, prefDeviceId) = runIsolated<(AppSettings, String?)>(
      'preferences.1.json',
      (AppSettings(excludedLanguages: excludedLanguages), null),
      () => _parsePreferences(
        readSlot('preferences.1.json'),
        excludedLanguages: excludedLanguages,
        warnings: warnings,
      ),
    );

    // 8. Device ID (`device.1.json:uid` takes precedence over `preferences:deviceId`)
    final deviceUid = runIsolated<String?>(
      'device.1.json',
      null,
      () => _parseDeviceUid(readSlot('device.1.json'), warnings),
    );
    final resolvedDeviceId =
        (deviceUid != null && deviceUid.isNotEmpty) ? deviceUid : prefDeviceId;

    // 9. Unlocked songs (dropped in v2; count & ignore gracefully)
    final skippedUnlockedCount = _countUnlockedKeys(
      readSlot('unlocked.1.json'),
    );
    if (skippedUnlockedCount > 0) {
      warnings.add(
        'Skipped $skippedUnlockedCount legacy locked-song key(s) '
        '(locked songs were removed in API v2)',
      );
    }

    final snapshot = UserDataSnapshot(
      customSongs: customSongs,
      crossTrackSyncState: crossTrackSyncState,
      favourites: favourites,
      playlists: playlists,
      history: history,
      tweaks: tweaks,
      settings: settings,
    );

    final report = LegacyMigrationReport(
      customSongsCount: customSongs.length,
      favouritesCount: favourites.length,
      playlistsCount: playlists.length,
      historyCount: history.length,
      tweaksCount: tweaks.length,
      excludedLanguagesCount: excludedLanguages.length,
      skippedUnlockedCount: skippedUnlockedCount,
      migratedDeviceId: resolvedDeviceId != null && resolvedDeviceId.isNotEmpty,
      customSongsSuspiciouslyEmpty: customSongsSuspiciouslyEmpty,
      warnings: warnings,
    );

    return LegacyMigrationResult(
      snapshot: snapshot,
      report: report,
      migratedDeviceId:
          (resolvedDeviceId != null && resolvedDeviceId.isNotEmpty)
              ? resolvedDeviceId
              : null,
    );
  }

  SongRef _legacySongRef(String songId, {required bool isCustom}) {
    if (isCustom) {
      return SongRef(songId: songId, isCustom: true);
    }
    final legacyInt = int.tryParse(songId.trim());
    return SongRef(
      songId: songId.trim(),
      isCustom: false,
      legacyPublicId: legacyInt,
    );
  }

  (List<CustomSong>, CrossTrackSyncState) _parseCustomSongsFile(
    String rawJson,
    List<String> warnings,
  ) {
    final decoded = _tryDecodeObject(rawJson, 'customsongs.1.json', warnings);
    if (decoded == null) return (const [], CrossTrackSyncState());

    final songs = <CustomSong>[];
    final rawSongs = decoded['songs'];
    if (rawSongs is List) {
      for (var idx = 0; idx < rawSongs.length; idx++) {
        final item = rawSongs[idx];
        if (item is! Map) continue;
        try {
          final map = _stringKeyMap(item);
          final id = _asString(map['id'])?.trim();
          final resolvedId =
              (id != null && id.isNotEmpty)
                  ? id
                  : _uuid.v4().replaceAll('-', '');

          final notationRaw = map['chordsNotation'];
          final ChordsNotation? notation;
          if (notationRaw is String) {
            notation = ChordsNotation.fromLegacyName(notationRaw);
          } else if (notationRaw is num) {
            notation = ChordsNotation.fromId(notationRaw.toInt());
          } else {
            notation = null;
          }

          final metadata = <String, Object?>{};
          void putIfPresent(String key, Object? value) {
            if (value != null && (value is! String || value.isNotEmpty)) {
              metadata[key] = value;
            }
          }

          putIfPresent('comment', _asString(map['comment']));
          putIfPresent('metre', _asString(map['metre']));
          putIfPresent('author', _asString(map['author']));
          putIfPresent('scroll_speed', _asDouble(map['scrollSpeed']));
          putIfPresent('initial_delay', _asDouble(map['initialDelay']));

          final origRaw = map['originalSongId']?.toString().trim();
          final origLegacyId = origRaw == null ? null : int.tryParse(origRaw);
          final origUuid =
              (origRaw != null && origRaw.isNotEmpty && origLegacyId == null)
                  ? origRaw
                  : null;

          songs.add(
            CustomSong(
              id: resolvedId,
              title: _asString(map['title']) ?? '',
              artist: _asString(map['categoryName']),
              content: _asString(map['content']) ?? '',
              versionNumber: _asInt(map['versionNumber']) ?? 1,
              createTimeMs: _asInt(map['createTime']) ?? 0,
              updateTimeMs: _asInt(map['updateTime']) ?? 0,
              chordsNotation: notation,
              language: _asString(map['language']),
              metadata: metadata,
              originalSongId: origUuid,
              originalSongLegacyId: origLegacyId,
            ),
          );
        } catch (e) {
          warnings.add('Skipped malformed custom song at index $idx: $e');
        }
      }
    }

    var syncState = CrossTrackSyncState();
    final rawSync = decoded['syncSessionData'];
    if (rawSync is Map) {
      try {
        final syncMap = _stringKeyMap(rawSync);
        final rawIdMap = syncMap['localIdToRemoteMap'];
        final rawTrash = syncMap['localTrash'];
        syncState = CrossTrackSyncState(
          lastLocalHash: _asString(syncMap['lastLocalHash']) ?? '',
          lastRemoteHash: _asString(syncMap['lastRemoteHash']) ?? '',
          localIdToRemoteMap: rawIdMap is Map
              ? rawIdMap.map((k, v) => MapEntry(k.toString(), v.toString()))
              : const {},
          localTrash: rawTrash is Map
              ? rawTrash.map(
                  (k, v) => MapEntry(k.toString(), _asInt(v) ?? 0),
                )
              : const {},
        );
      } catch (e) {
        warnings.add('Ignored malformed syncSessionData in customsongs.1.json: $e');
      }
    }

    return (songs, syncState);
  }

  List<SongRef> _parseFavourites(String? rawJson, List<String> warnings) {
    if (rawJson == null) return const [];
    final decoded = _tryDecodeObject(rawJson, 'favourites.1.json', warnings);
    if (decoded == null) return const [];
    final rawList = decoded['favourites'];
    if (rawList is! List) return const [];

    final seen = <String>{};
    final result = <SongRef>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final map = _stringKeyMap(item);
      final songId = (map['songId'] ?? '').toString().trim();
      if (songId.isEmpty) continue;
      final ref = _legacySongRef(songId, isCustom: map['custom'] == true);
      if (seen.add(ref.storageKey)) {
        result.add(ref);
      }
    }
    return result;
  }

  List<Playlist> _parsePlaylists(String? rawJson, List<String> warnings) {
    if (rawJson == null) return const [];
    final decoded = _tryDecodeObject(rawJson, 'playlist.1.json', warnings);
    if (decoded == null) return const [];
    final rawList = decoded['playlists'];
    if (rawList is! List) return const [];

    final result = <Playlist>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final map = _stringKeyMap(item);
      final idRaw = map['id'];
      final id =
          (idRaw != null && idRaw.toString().isNotEmpty)
              ? idRaw.toString()
              : _uuid.v4();
      final name = (map['name'] as String?) ?? '';
      final rawSongs = map['songs'];
      final songs = <SongRef>[];
      if (rawSongs is List) {
        for (final songItem in rawSongs) {
          if (songItem is! Map) continue;
          final songMap = _stringKeyMap(songItem);
          final songId = (songMap['songId'] ?? '').toString().trim();
          if (songId.isEmpty) continue;
          songs.add(
            _legacySongRef(songId, isCustom: songMap['custom'] == true),
          );
        }
      }
      result.add(Playlist(id: id, name: name, songs: songs));
    }
    return result;
  }

  List<HistoryEntry> _parseHistory(String? rawJson, List<String> warnings) {
    if (rawJson == null) return const [];
    final decoded = _tryDecodeObject(rawJson, 'history.1.json', warnings);
    if (decoded == null) return const [];
    final rawList = decoded['songs'];
    if (rawList is! List) return const [];

    final seen = <String>{};
    final result = <HistoryEntry>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final map = _stringKeyMap(item);
      final songId = (map['songId'] ?? '').toString().trim();
      if (songId.isEmpty) continue;
      final ref = _legacySongRef(songId, isCustom: map['custom'] == true);
      if (!seen.add(ref.storageKey)) continue;
      final ts = (map['timestamp'] as num?)?.toInt() ?? 0;
      result.add(HistoryEntry(songRef: ref, timestampMs: ts));
      if (result.length >= 50) break;
    }
    return result;
  }

  List<SongTweak> _parseMergedTweaks(
    String? transposeRaw,
    String? songTweakRaw,
    List<String> warnings,
  ) {
    final byKey = <String, SongTweak>{};

    if (transposeRaw != null) {
      final decoded = _tryDecodeObject(
        transposeRaw,
        'transpose.1.json',
        warnings,
      );
      final rawList = decoded?['songs'];
      if (rawList is List) {
        for (final item in rawList) {
          if (item is! Map) continue;
          final map = _stringKeyMap(item);
          final songId = (map['songId'] ?? '').toString().trim();
          final transposition = (map['transposition'] as num?)?.toInt() ?? 0;
          if (songId.isEmpty || transposition == 0) continue;
          final ref = _legacySongRef(songId, isCustom: map['custom'] == true);
          byKey[ref.storageKey] = SongTweak(
            songRef: ref,
            transposition: transposition,
          );
        }
      }
    }

    if (songTweakRaw != null) {
      final decoded = _tryDecodeObject(
        songTweakRaw,
        'songtweak.1.json',
        warnings,
      );
      final rawList = decoded?['songs'];
      if (rawList is List) {
        for (final item in rawList) {
          if (item is! Map) continue;
          final map = _stringKeyMap(item);
          final songId = (map['songId'] ?? '').toString().trim();
          final namespaceId = (map['namespaceId'] as num?)?.toInt();
          final speed = (map['autoscrollSpeed'] as num?)?.toDouble();
          // SongNamespace.id: Public=1, Custom=2 (skip Antechamber=3, Ephemeral=4).
          if (songId.isEmpty || speed == null) continue;
          if (namespaceId != 1 && namespaceId != 2) continue;
          final ref = _legacySongRef(songId, isCustom: namespaceId == 2);
          final existing = byKey[ref.storageKey];
          byKey[ref.storageKey] = existing == null
              ? SongTweak(songRef: ref, autoscrollSpeed: speed)
              : existing.copyWith(autoscrollSpeed: speed);
        }
      }
    }

    return byKey.values.toList(growable: false);
  }

  List<String> _parseExclusions(String? rawJson, List<String> warnings) {
    if (rawJson == null) return const [];
    final decoded = _tryDecodeObject(rawJson, 'exclusion.2.json', warnings);
    final rawList = decoded?['languages'];
    if (rawList is! List) return const [];
    return rawList
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
  }

  (AppSettings, String?) _parsePreferences(
    String? rawJson, {
    required List<String> excludedLanguages,
    required List<String> warnings,
  }) {
    var settings = AppSettings(excludedLanguages: excludedLanguages);
    String? prefDeviceId;
    if (rawJson == null) return (settings, null);

    final decoded = _tryDecodeObject(rawJson, 'preferences.1.json', warnings);
    final rawEntries = decoded?['entries'];
    if (rawEntries is! List) return (settings, null);

    for (final item in rawEntries) {
      if (item is! Map) continue;
      final entry = _stringKeyMap(item);
      final name = entry['name'] as String?;
      final valueRaw = entry['value'];
      if (name == null || valueRaw is! Map) continue;
      final value = _stringKeyMap(valueRaw);

      final strVal = value['stringValue'] as String?;
      final longVal = (value['longValue'] as num?)?.toInt();
      final floatVal = (value['floatValue'] as num?)?.toDouble();
      final boolVal = value['booleanValue'] as bool?;

      switch (name) {
        case 'appLanguage':
          if (strVal != null) settings = settings.copyWith(appLanguage: strVal);
        case 'chordsNotationId':
          final notation = ChordsNotation.fromId(longVal);
          if (notation != null) {
            settings = settings.copyWith(chordsNotation: notation);
          }
        case 'colorSchemeId':
          if (longVal != null) {
            settings = settings.copyWith(
              colorScheme: ColorSchemePreference.fromId(longVal),
            );
          }
        case 'chordsInstrument':
          if (longVal != null) {
            settings = settings.copyWith(
              chordsInstrument: ChordsInstrument.fromId(longVal),
            );
          }
        case 'chordsDisplayStyle':
          if (longVal != null) {
            settings = settings.copyWith(
              chordsDisplayStyle: ChordsDisplayStyle.fromId(longVal),
            );
          }
        case 'chordDiagramStyle':
          if (longVal != null) {
            settings = settings.copyWith(
              chordDiagramStyle: ChordDiagramStyle.fromId(longVal),
            );
          }
        case 'fontTypefaceId':
          if (strVal != null) {
            settings = settings.copyWith(
              fontFamily: FontFamilyPreference.fromId(strVal),
            );
          }
        case 'chordsEditorFontTypeface':
          if (strVal != null) {
            settings = settings.copyWith(
              editorFontFamily: FontFamilyPreference.fromId(strVal),
            );
          }
        case 'fontsize':
          if (floatVal != null) settings = settings.copyWith(fontSize: floatVal);
        case 'autoscrollSpeed':
          if (floatVal != null) {
            settings = settings.copyWith(autoscrollSpeed: floatVal);
          }
        case 'autoscrollSpeedAutoAdjustment':
          if (boolVal != null) {
            settings = settings.copyWith(
              autoscrollSpeedAutoAdjustment: boolVal,
            );
          }
        case 'autoscrollSpeedVolumeKeys':
          if (boolVal != null) {
            settings = settings.copyWith(autoscrollSpeedVolumeKeys: boolVal);
          }
        case 'autoscrollAutostart':
          if (boolVal != null) {
            settings = settings.copyWith(autoscrollAutostart: boolVal);
          }
        case 'autoscrollForwardNextSong':
          if (boolVal != null) {
            settings = settings.copyWith(autoscrollForwardNextSong: boolVal);
          }
        case 'autoscrollShowEyeFocus':
          if (boolVal != null) {
            settings = settings.copyWith(autoscrollShowEyeFocus: boolVal);
          }
        case 'autoscrollIndividualSpeed':
          if (boolVal != null) {
            settings = settings.copyWith(autoscrollIndividualSpeed: boolVal);
          }
        case 'mediaButtonBehaviour':
          if (longVal != null) {
            settings = settings.copyWith(
              mediaButtonBehaviour: MediaButtonBehaviour.fromId(longVal),
            );
          }
        case 'customSongsOrdering':
          if (longVal != null) {
            settings = settings.copyWith(
              customSongsOrdering: CustomSongsOrdering.fromId(longVal),
            );
          }
        case 'castScrollControl':
          if (longVal != null) {
            settings = settings.copyWith(
              castScrollControl: CastScrollControl.fromId(longVal),
            );
          }
        case 'homeScreen':
          if (longVal != null) {
            settings = settings.copyWith(
              homeScreen: HomeScreenPreference.fromId(longVal),
            );
          }
        case 'randomFavouriteSongsOnly':
        case 'randomPlaylistSongs':
          if (boolVal != null) {
            settings = settings.copyWith(
              randomPlaylistSongs: settings.randomPlaylistSongs || boolVal,
            );
          }
        case 'restoreTransposition':
          if (boolVal != null) {
            settings = settings.copyWith(restoreTransposition: boolVal);
          }
        case 'keepScreenOn':
          if (boolVal != null) {
            settings = settings.copyWith(keepScreenOn: boolVal);
          }
        case 'trimWhitespaces':
          if (boolVal != null) {
            settings = settings.copyWith(trimWhitespaces: boolVal);
          }
        case 'horizontalScroll':
          if (boolVal != null) {
            settings = settings.copyWith(horizontalScroll: boolVal);
          }
        case 'forceSharpNotes':
          if (boolVal != null) {
            settings = settings.copyWith(forceSharpNotes: boolVal);
          }
        case 'songLyricsSearch':
          if (boolVal != null) {
            settings = settings.copyWith(songLyricsSearch: boolVal);
          }
        case 'syncBackupAutomatically':
          if (boolVal != null) {
            settings = settings.copyWith(syncBackupAutomatically: boolVal);
          }
        case 'saveCustomSongsBackups':
          if (boolVal != null) {
            settings = settings.copyWith(saveCustomSongsBackups: boolVal);
          }
        case 'keepCustomSongsInSync':
          if (boolVal != null) {
            settings = settings.copyWith(keepCustomSongsInSync: boolVal);
          }
        case 'lastDriveBackupTimestamp':
          if (longVal != null) {
            settings = settings.copyWith(lastDriveBackupTimestamp: longVal);
          }
        case 'deviceId':
          if (strVal != null && strVal.trim().isNotEmpty) {
            prefDeviceId = strVal.trim();
          }
        // Dropped v1 preferences: adsStatus, purchasedAdFree, anonymousUsageData,
        // updateDbOnStartup, appExecutionCount, lastAppVersionCode, userAuthToken.
        default:
          break;
      }
    }

    return (settings, prefDeviceId);
  }

  String? _parseDeviceUid(String? rawJson, List<String> warnings) {
    if (rawJson == null) return null;
    final decoded = _tryDecodeObject(rawJson, 'device.1.json', warnings);
    final uid = decoded?['uid'] as String?;
    return uid?.trim();
  }

  int _countUnlockedKeys(String? rawJson) {
    if (rawJson == null) return 0;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map && decoded['keys'] is List) {
        return (decoded['keys'] as List).length;
      }
    } catch (_) {}
    return 0;
  }

  Map<String, Object?>? _tryDecodeObject(
    String rawJson,
    String sourceName,
    List<String> warnings,
  ) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map) {
        return _stringKeyMap(decoded);
      }
      warnings.add('Ignoring $sourceName: expected JSON object');
    } catch (e) {
      warnings.add('Failed to parse $sourceName: $e');
    }
    return null;
  }

  static Map<String, Object?> _stringKeyMap(Map<Object?, Object?> input) {
    return input.map((k, v) => MapEntry(k.toString(), v));
  }

  static String? _asString(Object? value) {
    if (value == null) return null;
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    return null;
  }

  static int? _asInt(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }
}
