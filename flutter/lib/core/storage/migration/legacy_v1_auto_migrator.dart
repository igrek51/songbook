import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/secure_kv.dart';
import '../catalog_store.dart';
import '../device_identity_service.dart';
import '../storage_providers.dart';
import '../user_data_store.dart';
import 'legacy_v1_dir_reader.dart';
import 'legacy_v1_migrator.dart';

/// One-time startup migrator that detects legacy Android v1 internal JSON files
/// (e.g. `/data/data/igrek.songbook/files/*.json`) on in-place upgrade and
/// imports them seamlessly into Drift before the first frame.
class LegacyV1AutoMigrator {
  LegacyV1AutoMigrator({
    required this.userStore,
    required this.catalogStore,
    required this.deviceIdentity,
    required this.kvStore,
    LegacyV1Migrator? migrator,
    Future<String?> Function()? directoryResolver,
  }) : _migrator = migrator ?? LegacyV1Migrator(),
       _directoryResolver = directoryResolver ?? resolveLegacyV1DirectoryPath;

  static const String _migratedKey = 'legacy_v1_dir_migrated_v1';

  final UserDataStore userStore;
  final CatalogStore catalogStore;
  final DeviceIdentityService deviceIdentity;
  final SecureKvStore kvStore;
  final LegacyV1Migrator _migrator;
  final Future<String?> Function() _directoryResolver;

  Future<LegacyMigrationReport?> migrateIfNeeded() async {
    final already = await kvStore.read(_migratedKey);
    if (already == '1') return null;

    final dirPath = await _directoryResolver();
    if (dirPath == null || dirPath.trim().isEmpty) {
      return null;
    }

    final files = await readLegacyV1FilesFromDirectory(dirPath);
    if (files.isEmpty) {
      await kvStore.write(_migratedKey, '1');
      return null;
    }

    final result = _migrator.migrateFromFiles(files);
    await userStore.importSnapshot(result.snapshot, replace: false);
    await userStore.saveSettings(result.snapshot.settings);

    if (result.migratedDeviceId != null &&
        result.migratedDeviceId!.trim().isNotEmpty) {
      await deviceIdentity.setDeviceId(result.migratedDeviceId!);
    }

    // Remap legacy integer public song IDs to catalog UUIDs if catalog is seeded.
    final songs = await catalogStore.getAllSongs();
    if (songs.isNotEmpty) {
      final legacyToUuid = <int, String>{
        for (final s in songs)
          if (s.legacyId != null) s.legacyId!: s.id,
      };
      if (legacyToUuid.isNotEmpty) {
        await userStore.remapLegacyPublicSongIds(legacyToUuid);
      }
    }

    await kvStore.write(_migratedKey, '1');
    return result.report;
  }
}

final legacyV1AutoMigratorProvider = Provider<LegacyV1AutoMigrator>((ref) {
  return LegacyV1AutoMigrator(
    userStore: ref.watch(userDataStoreProvider),
    catalogStore: ref.watch(catalogStoreProvider),
    deviceIdentity: ref.watch(deviceIdentityServiceProvider),
    kvStore: ref.watch(secureKvStoreProvider),
  );
});
