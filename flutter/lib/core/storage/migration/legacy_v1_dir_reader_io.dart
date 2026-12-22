import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'legacy_v1_migrator.dart';

const String _dailyBackupSuffix = '-customsongs.json';

/// Resolves the primary Android v1 internal `files/` directory when running on Android.
Future<String?> resolveLegacyV1DirectoryPath() async {
  if (!Platform.isAndroid) return null;
  try {
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  } catch (_) {
    return null;
  }
}

/// Reads Android v1 internal JSON files (and their `.write.bak` and `.bak`
/// mirrors) from [directoryPath] (e.g. `/data/data/igrek.songbook/files`).
/// Strictly read-only: never modifies or deletes any v1 file.
Future<Map<String, String>> readLegacyV1FilesFromDirectory(
  String directoryPath,
) async {
  final dir = Directory(directoryPath);
  if (!dir.existsSync()) return const {};

  final result = <String, String>{};
  for (final filename in LegacyV1Migrator.knownFilenames) {
    for (final candidate in [filename, '$filename.write.bak', '$filename.bak']) {
      final file = File('${dir.path}${Platform.pathSeparator}$candidate');
      if (file.existsSync()) {
        try {
          final content = await file.readAsString();
          result[candidate] = content;
        } catch (_) {
          // Ignore individual unreadable/corrupt file so other slots still migrate.
        }
      }
    }
  }
  return result;
}

/// Scans all known Android v1 storage locations (primary internal `files/`,
/// external fallback `Android/data/.../files/data/`, and 14-day rolling
/// `backup/customsongs/YYYY-MM-DD-customsongs.json` snapshots) in strictly
/// read-only mode.
Future<LegacyV1ScanResult> scanLegacyV1DeviceData({
  List<String>? overrideDataDirs,
  List<String>? overrideBackupDirs,
}) async {
  final dataDirs = <String>[];
  final backupDirs = <String>[];

  if (overrideDataDirs != null || overrideBackupDirs != null) {
    if (overrideDataDirs != null) dataDirs.addAll(overrideDataDirs);
    if (overrideBackupDirs != null) backupDirs.addAll(overrideBackupDirs);
  } else if (Platform.isAndroid) {
    try {
      final supportDir = await getApplicationSupportDirectory();
      dataDirs.add(supportDir.path);
      backupDirs.add(
        '${supportDir.path}${Platform.pathSeparator}backup'
        '${Platform.pathSeparator}customsongs',
      );
    } catch (_) {}
    try {
      final extDir = await getExternalStorageDirectory();
      if (extDir != null) {
        dataDirs.add('${extDir.path}${Platform.pathSeparator}data');
        backupDirs.add(
          '${extDir.path}${Platform.pathSeparator}backup'
          '${Platform.pathSeparator}customsongs',
        );
      }
    } catch (_) {}
  } else {
    return LegacyV1ScanResult.empty;
  }

  final filesByName = <String, String>{};
  final rawFilesForExport = <String, String>{};
  final scannedDirectories = <String>[];

  for (var dirIdx = 0; dirIdx < dataDirs.length; dirIdx++) {
    final dirPath = dataDirs[dirIdx];
    final dir = Directory(dirPath);
    if (!dir.existsSync()) continue;
    scannedDirectories.add(dirPath);
    final dirFiles = await readLegacyV1FilesFromDirectory(dirPath);
    final exportPrefix = dirIdx == 0 ? 'files' : 'files_fallback_$dirIdx';
    for (final entry in dirFiles.entries) {
      rawFilesForExport['$exportPrefix/${entry.key}'] = entry.value;
      // Primary directory wins when non-empty; secondary fills missing/empty slots.
      final existing = filesByName[entry.key];
      if (existing == null || existing.trim().isEmpty) {
        filesByName[entry.key] = entry.value;
      }
    }
  }

  final migrator = LegacyV1Migrator();
  final dailyBackups = <LegacyDailyBackupInfo>[];
  final seenBackupNames = <String>{};

  for (final backupDirPath in backupDirs) {
    final backupDir = Directory(backupDirPath);
    if (!backupDir.existsSync()) continue;
    scannedDirectories.add(backupDirPath);
    try {
      final entities = backupDir.listSync();
      for (final entity in entities) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : entity.path.split(Platform.pathSeparator).last;
        if (!name.endsWith(_dailyBackupSuffix)) continue;
        try {
          final content = await entity.readAsString();
          if (content.trim().isEmpty) continue;
          final exportKey = seenBackupNames.add(name)
              ? 'backup/customsongs/$name'
              : 'backup/customsongs/${dailyBackups.length}_$name';
          rawFilesForExport[exportKey] = content;
          final dateLabel = name.substring(
            0,
            name.length - _dailyBackupSuffix.length,
          );
          final parsedSongs = migrator.parseCustomSongsExport(content);
          dailyBackups.add(
            LegacyDailyBackupInfo(
              filename: name,
              dateLabel: dateLabel,
              content: content,
              songCount: parsedSongs.length,
              sourcePath: entity.path,
            ),
          );
        } catch (_) {
          // Skip individual unreadable daily backup.
        }
      }
    } catch (_) {}
  }

  dailyBackups.sort((a, b) => b.dateLabel.compareTo(a.dateLabel));

  return LegacyV1ScanResult(
    filesByName: filesByName,
    rawFilesForExport: rawFilesForExport,
    dailyCustomSongBackups: dailyBackups,
    scannedDirectories: scannedDirectories,
  );
}
