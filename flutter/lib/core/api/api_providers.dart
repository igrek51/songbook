import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_build_config.dart';
import '../storage/storage_providers.dart';
import 'api_client.dart';
import 'catalog_api_client.dart';
import 'catalog_seed_loader.dart';
import 'catalog_sync_service.dart';

class ApiServerOriginNotifier extends Notifier<String> {
  @override
  String build() => kDefaultApiServerOrigin;

  void setOrigin(String normalizedOrigin) {
    if (state != normalizedOrigin) {
      state = normalizedOrigin;
    }
  }

  void reset() {
    setOrigin(kDefaultApiServerOrigin);
  }
}

final apiServerOriginProvider =
    NotifierProvider<ApiServerOriginNotifier, String>(
      ApiServerOriginNotifier.new,
    );

final apiBaseUrlProvider = Provider<String>((ref) {
  return buildApiV2BaseUrl(ref.watch(apiServerOriginProvider));
});

final songbookDioProvider = Provider<Dio>((ref) {
  final dio = createSongbookDio(
    identityService: ref.watch(deviceIdentityServiceProvider),
    baseUrl: ref.watch(apiBaseUrlProvider),
  );
  ref.onDispose(dio.close);
  return dio;
});

final catalogApiClientProvider = Provider<CatalogApiClient>((ref) {
  return CatalogApiClient(ref.watch(songbookDioProvider));
});

final catalogSeedLoaderProvider = Provider<CatalogSeedLoader>((ref) {
  return CatalogSeedLoader(
    catalogStore: ref.watch(catalogStoreProvider),
    userDataStore: ref.watch(userDataStoreProvider),
    enabled: !kIsFossBuild,
  );
});

final catalogSyncServiceProvider = Provider<CatalogSyncService>((ref) {
  return CatalogSyncService(
    api: ref.watch(catalogApiClientProvider),
    catalogStore: ref.watch(catalogStoreProvider),
    userDataStore: ref.watch(userDataStoreProvider),
    seedLoader: ref.watch(catalogSeedLoaderProvider),
  );
});
