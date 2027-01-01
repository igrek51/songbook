import 'package:dio/dio.dart';

import '../storage/device_identity_service.dart';
import 'api_exception.dart';

const String kDefaultApiV2BaseUrl = String.fromEnvironment(
  'SONGBOOK_API_BASE_URL',
  defaultValue: 'https://songbook.igrek.dev/api/v2',
);

const String kApiServerUrlKvKey = 'songbook.api_server_url_v1';
const String kCatalogSyncServerUrlKvKey = 'songbook.catalog_sync_server_url_v1';

/// Default server origin (protocol + host + optional non-default port) derived
/// from [kDefaultApiV2BaseUrl], e.g. `https://songbook.igrek.dev`.
String get kDefaultApiServerOrigin =>
    extractApiServerOrigin(kDefaultApiV2BaseUrl) ?? 'https://songbook.igrek.dev';

/// Extracts `scheme://host[:port]` from a full URL, or `null` if invalid.
String? extractApiServerOrigin(String raw) {
  final parsed = Uri.tryParse(raw.trim());
  if (parsed == null) return null;
  final scheme = parsed.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  if (parsed.host.isEmpty) return null;
  final defaultPort = scheme == 'https' ? 443 : 80;
  final includePort = parsed.hasPort && parsed.port != defaultPort;
  final hostPart = parsed.host.contains(':')
      ? '[${parsed.host}]'
      : parsed.host;
  return includePort
      ? '$scheme://$hostPart:${parsed.port}'
      : '$scheme://$hostPart';
}

/// Validates and normalizes a user-configured Songbook server origin.
///
/// Accepts only `http://` or `https://` protocol and hostname (plus optional
/// port), with no path (other than an optional trailing `/`), credentials,
/// query string, or fragment. Returns `null` if invalid.
String? normalizeApiServerOrigin(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = Uri.tryParse(trimmed);
  if (parsed == null) return null;
  final scheme = parsed.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  if (parsed.host.isEmpty) return null;
  if (parsed.userInfo.isNotEmpty || parsed.hasQuery || parsed.hasFragment) {
    return null;
  }
  if (parsed.path.isNotEmpty && parsed.path != '/') {
    return null;
  }
  return extractApiServerOrigin(trimmed);
}

/// Builds the full API v2 base URL (`<origin>/api/v2`) from a server origin.
String buildApiV2BaseUrl(String origin) {
  final normalized = normalizeApiServerOrigin(origin) ?? kDefaultApiServerOrigin;
  return '$normalized/api/v2';
}

/// Returns a short display host (with non-default port) for [baseUrlOrOrigin].
String formatApiServerHost(String baseUrlOrOrigin) {
  final parsed = Uri.tryParse(baseUrlOrOrigin);
  if (parsed == null || parsed.host.isEmpty) {
    return 'songbook.igrek.dev';
  }
  final defaultPort = parsed.scheme.toLowerCase() == 'https' ? 443 : 80;
  if (parsed.hasPort && parsed.port != defaultPort) {
    return '${parsed.host}:${parsed.port}';
  }
  return parsed.host;
}

/// Creates a configured [Dio] client for Songbook API v2 with automatic
/// `X-Songbook-Device-Id` and scoped `/admin` `X-Auth-Token` injection.
Dio createSongbookDio({
  required DeviceIdentityService identityService,
  String baseUrl = kDefaultApiV2BaseUrl,
  HttpClientAdapter? httpClientAdapter,
  Duration connectTimeout = const Duration(seconds: 15),
  Duration receiveTimeout = const Duration(seconds: 30),
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
      headers: const <String, Object?>{
        'Accept': 'application/json',
      },
      contentType: Headers.jsonContentType,
    ),
  );

  if (httpClientAdapter != null) {
    dio.httpClientAdapter = httpClientAdapter;
  }

  dio.interceptors.add(_SongbookAuthInterceptor(identityService));
  return dio;
}

class _SongbookAuthInterceptor extends Interceptor {
  _SongbookAuthInterceptor(this._identityService);

  final DeviceIdentityService _identityService;

  static bool _isPublicCatalogRead(RequestOptions options) {
    final path = options.path;
    return options.method.toUpperCase() == 'GET' &&
        (path == '/catalog' || path.startsWith('/catalog/'));
  }

  static bool _isStatelessDriveOAuthPath(RequestOptions options) {
    final path = options.path;
    return path == '/drive/oauth' || path.startsWith('/drive/oauth/');
  }

  static bool _isSameOriginAsBaseUrl(RequestOptions options) {
    final baseUri = Uri.tryParse(options.baseUrl);
    final reqUri = options.uri;
    if (baseUri == null || baseUri.host.isEmpty || reqUri.host.isEmpty) {
      return true;
    }
    return baseUri.host == reqUri.host;
  }

  static bool _isAdminPath(RequestOptions options) {
    final path = options.path;
    return path == '/admin' || path.startsWith('/admin/');
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      if (!_isPublicCatalogRead(options) &&
          !_isStatelessDriveOAuthPath(options) &&
          _isSameOriginAsBaseUrl(options) &&
          !options.headers.containsKey('X-Songbook-Device-Id')) {
        final deviceId = await _identityService.getOrCreateDeviceId();
        options.headers['X-Songbook-Device-Id'] = deviceId;
      }

      if (_isAdminPath(options) && !options.headers.containsKey('X-Auth-Token')) {
        final adminToken = await _identityService.getAdminToken();
        if (adminToken != null && adminToken.isNotEmpty) {
          options.headers['X-Auth-Token'] = adminToken;
        }
      }

      handler.next(options);
    } catch (error) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          message: 'Failed to prepare authentication headers',
        ),
      );
    }
  }
}

/// Runs a [Dio] request and normalizes errors into [ApiException].
Future<T> runApiRequest<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on ApiException {
    rethrow;
  } on DioException catch (error) {
    throw ApiException.fromDioException(error);
  }
}
