import 'package:dio/dio.dart';

import '../storage/device_identity_service.dart';
import 'api_exception.dart';

const String kDefaultApiV2BaseUrl = String.fromEnvironment(
  'SONGBOOK_API_BASE_URL',
  defaultValue: 'https://songbook.igrek.dev/api/v2',
);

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
