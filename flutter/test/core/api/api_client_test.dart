import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/api/api_client.dart';
import 'package:songbook/core/api/api_exception.dart';
import 'package:songbook/core/config/app_build_config.dart';
import 'package:songbook/core/models/app_settings.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/platform/secure_kv.dart';

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: const {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

void main() {
  late InMemorySecureKvStore kv;
  late DeviceIdentityService identity;

  setUp(() async {
    kv = InMemorySecureKvStore();
    identity = DeviceIdentityService(kv);
    await identity.setDeviceId('0123456789abcdef0123456789abcdef');
    await identity.setAdminToken('secret_admin_token_xyz');
  });

  test('injects X-Songbook-Device-Id and scoped X-Auth-Token accurately', () async {
    final adapter = _FakeHttpAdapter((_) async => _jsonResponse({'ok': true}));
    final dio = createSongbookDio(
      identityService: identity,
      httpClientAdapter: adapter,
    );

    // Public catalog GET omits device & admin headers.
    await dio.get<Object?>('/catalog/manifest');
    expect(
      adapter.requests.last.headers.containsKey('X-Songbook-Device-Id'),
      isFalse,
    );
    expect(adapter.requests.last.headers.containsKey('X-Auth-Token'), isFalse);

    // User endpoint includes device ID only.
    await dio.get<Object?>('/accounts/me/proposals');
    expect(
      adapter.requests.last.headers['X-Songbook-Device-Id'],
      '0123456789abcdef0123456789abcdef',
    );
    expect(adapter.requests.last.headers.containsKey('X-Auth-Token'), isFalse);

    // Admin endpoint includes both device ID and admin token.
    await dio.get<Object?>('/admin/me');
    expect(
      adapter.requests.last.headers['X-Auth-Token'],
      'secret_admin_token_xyz',
    );
  });

  test('parses 410 resync_required and 429 rate_limited into ApiException', () async {
    final adapter = _FakeHttpAdapter((options) async {
      if (options.path == '/catalog/changes') {
        return _jsonResponse(
          {
            'error': 'Revision too old',
            'type': 'ResyncRequired',
            'code': 'resync_required',
          },
          statusCode: 410,
        );
      }
      return _jsonResponse(
        {
          'error': 'Too many requests',
          'type': 'RateLimited',
          'code': 'rate_limited',
        },
        statusCode: 429,
      );
    });
    final dio = createSongbookDio(
      identityService: identity,
      httpClientAdapter: adapter,
    );

    await expectLater(
      () => runApiRequest(() => dio.get<Object?>('/catalog/changes')),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 410)
            .having((e) => e.isResyncRequired, 'isResyncRequired', isTrue),
      ),
    );

    await expectLater(
      () => runApiRequest(() => dio.post<Object?>('/proposals')),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 429)
            .having((e) => e.isRateLimited, 'isRateLimited', isTrue),
      ),
    );
  });

  test('translates network connection failure into network_error ApiException', () async {
    final adapter = _FakeHttpAdapter((options) async {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    });
    final dio = createSongbookDio(
      identityService: identity,
      httpClientAdapter: adapter,
    );

    await expectLater(
      () => runApiRequest(() => dio.get<Object?>('/catalog/manifest')),
      throwsA(
        isA<ApiException>().having(
          (e) => e.isNetworkError,
          'isNetworkError',
          isTrue,
        ),
      ),
    );
  });

  test('extracts FastAPI detail and omits verbose Dio boilerplate on 404', () async {
    final adapter = _FakeHttpAdapter((options) async {
      if (options.path == '/missing-json') {
        return _jsonResponse({'detail': 'Not Found'}, statusCode: 404);
      }
      return ResponseBody.fromString(
        '<html>404</html>',
        404,
        headers: const {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    });
    final dio = createSongbookDio(
      identityService: identity,
      httpClientAdapter: adapter,
    );

    await expectLater(
      () => runApiRequest(() => dio.get<Object?>('/missing-json')),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 404)
            .having((e) => e.message, 'message', 'Not Found'),
      ),
    );

    await expectLater(
      () => runApiRequest(() => dio.get<Object?>('/missing-html')),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 404)
            .having((e) => e.message, 'message', 'Server returned HTTP 404'),
      ),
    );
  });

  test('normalizes self-hosted API server origins and rejects paths', () {
    expect(kDefaultApiServerOrigin, 'https://songbook.igrek.dev');
    expect(
      normalizeApiServerOrigin('https://songbook.igrek.dev/'),
      'https://songbook.igrek.dev',
    );
    expect(
      normalizeApiServerOrigin('HTTPS://SelfHost.Example.com'),
      'https://selfhost.example.com',
    );
    expect(
      normalizeApiServerOrigin('https://selfhost.example.com:443'),
      'https://selfhost.example.com',
    );
    expect(
      normalizeApiServerOrigin('http://192.168.1.10:8000/'),
      'http://192.168.1.10:8000',
    );
    expect(normalizeApiServerOrigin(''), isNull);
    expect(normalizeApiServerOrigin('https://selfhost.example.com/api'), isNull);
    expect(
      normalizeApiServerOrigin('https://selfhost.example.com/api/v2'),
      isNull,
    );
    expect(normalizeApiServerOrigin('ftp://example.com'), isNull);
    expect(normalizeApiServerOrigin('https://user:pass@example.com'), isNull);
    expect(normalizeApiServerOrigin('https://example.com?x=1'), isNull);
    expect(normalizeApiServerOrigin('https://example.com#frag'), isNull);

    expect(
      buildApiV2BaseUrl('https://selfhost.example.com'),
      'https://selfhost.example.com/api/v2',
    );
    expect(
      buildApiV2BaseUrl('http://192.168.1.10:8000'),
      'http://192.168.1.10:8000/api/v2',
    );
    expect(
      formatApiServerHost('https://songbook.igrek.dev/api/v2'),
      'songbook.igrek.dev',
    );
    expect(
      formatApiServerHost('https://songbook.igrek.dev:443'),
      'songbook.igrek.dev',
    );
    expect(
      formatApiServerHost('http://192.168.1.10:8000/api/v2'),
      '192.168.1.10:8000',
    );
  });

  test('refreshCatalogOnStartup default follows FOSS build flag', () {
    expect(kDefaultRefreshCatalogOnStartup, equals(!kIsFossBuild));
    expect(AppSettings().refreshCatalogOnStartup, equals(!kIsFossBuild));
    expect(
      AppSettings.fromJson(const {}).refreshCatalogOnStartup,
      equals(!kIsFossBuild),
    );
  });
}
