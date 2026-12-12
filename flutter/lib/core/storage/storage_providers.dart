import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/secure_kv.dart';
import 'catalog_store.dart';
import 'device_identity_service.dart';
import 'drift/drift_catalog_store.dart';
import 'drift/drift_user_data_store.dart';
import 'drift/songbook_database.dart';
import 'user_data_store.dart';

final songbookDatabaseProvider = Provider<SongbookDatabase>((ref) {
  final db = SongbookDatabase();
  ref.onDispose(db.close);
  return db;
});

final catalogStoreProvider = Provider<CatalogStore>((ref) {
  return DriftCatalogStore(ref.watch(songbookDatabaseProvider));
});

final userDataStoreProvider = Provider<UserDataStore>((ref) {
  return DriftUserDataStore(ref.watch(songbookDatabaseProvider));
});

final secureKvStoreProvider = Provider<SecureKvStore>((ref) {
  return createPlatformSecureKvStore();
});

final deviceIdentityServiceProvider = Provider<DeviceIdentityService>((ref) {
  return DeviceIdentityService(ref.watch(secureKvStoreProvider));
});
