import 'legacy_v1_migrator.dart';

Future<String?> resolveLegacyV1DirectoryPath() async => null;

Future<Map<String, String>> readLegacyV1FilesFromDirectory(
  String directoryPath,
) async => const {};

Future<LegacyV1ScanResult> scanLegacyV1DeviceData({
  List<String>? overrideDataDirs,
  List<String>? overrideBackupDirs,
}) async => LegacyV1ScanResult.empty;
