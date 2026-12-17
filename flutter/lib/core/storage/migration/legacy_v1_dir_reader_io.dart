import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'legacy_v1_migrator.dart';

/// Resolves the Android v1 internal `files/` directory when running on Android.
Future<String?> resolveLegacyV1DirectoryPath() async {
  if (!Platform.isAndroid) return null;
  try {
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  } catch (_) {
    return null;
  }
}

/// Reads Android v1 internal JSON files (and their `.write.bak` mirrors) from
/// [directoryPath] (e.g. `/data/data/igrek.songbook/files`).
Future<Map<String, String>> readLegacyV1FilesFromDirectory(
  String directoryPath,
) async {
  final dir = Directory(directoryPath);
  if (!dir.existsSync()) return const {};

  final result = <String, String>{};
  for (final filename in LegacyV1Migrator.knownFilenames) {
    for (final candidate in [filename, '$filename.write.bak']) {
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
