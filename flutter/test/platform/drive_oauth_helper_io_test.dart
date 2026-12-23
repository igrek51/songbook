import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/features/settings/backup_service.dart';
import 'package:songbook/platform/drive_oauth_helper_io.dart';
import 'package:songbook/platform/platform_bridge_interface.dart';
import 'package:songbook/platform/secure_kv.dart';

class _FakeDriveBackupClient extends DriveBackupClient {
  _FakeDriveBackupClient({this.completeResult = true})
    : super(kv: InMemorySecureKvStore(), clientId: 'test-client');

  final bool completeResult;
  String? receivedRedirectUri;
  Uri? receivedCallbackUri;
  int completeCalls = 0;

  @override
  Future<Uri> beginAuthorization({
    required String redirectUri,
    dynamic random,
  }) async {
    receivedRedirectUri = redirectUri;
    return Uri.parse(
      'https://accounts.google.com/o/oauth2/v2/auth?redirect_uri=${Uri.encodeQueryComponent(redirectUri)}&state=abc',
    );
  }

  @override
  Future<bool> completeAuthorizationCallback(Uri callbackUri) async {
    completeCalls++;
    receivedCallbackUri = callbackUri;
    return completeResult;
  }
}

class _FakePlatformBridge implements PlatformBridge {
  _FakePlatformBridge({this.openResult = true, this.onOpenUrl});

  final bool openResult;
  final Future<void> Function(String url)? onOpenUrl;
  String? openedUrl;

  @override
  bool get supportsSafFolderBackup => false;

  @override
  bool get supportsNativeFilePicker => false;

  @override
  Stream<PlatformEvent> get events => const Stream<PlatformEvent>.empty();

  @override
  Future<void> setWakeLock(bool enabled) async {}

  @override
  Future<void> setVolumeKeyIntercept(bool enabled) async {}

  @override
  Future<void> setMediaButtonIntercept(bool enabled) async {}

  @override
  Future<String?> getInitialDeepLink() async => null;

  @override
  Future<String?> pickBackupFolder() async => null;

  @override
  Future<bool> writeBackupToFolder({
    required String folderUri,
    required String filename,
    required String content,
    String mimeType = 'application/json',
  }) async => false;

  @override
  Future<String?> readBackupFromFolder({
    required String folderUri,
    required String filename,
  }) async => null;

  @override
  Future<PickedTextFile?> pickOpenTextFile() async => null;

  @override
  Future<bool> saveTextFile({
    required String suggestedName,
    required String content,
    String mimeType = 'application/json',
  }) async => false;

  @override
  Future<PickedBinaryFile?> pickOpenBinaryFile({
    String accept = '.zip,application/zip',
  }) async => null;

  @override
  Future<bool> saveBinaryFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/zip',
  }) async => false;

  @override
  Future<bool> shareText({required String text, String? subject}) async =>
      false;

  @override
  Future<bool> openExternalUrl(String url) async {
    openedUrl = url;
    if (onOpenUrl != null) {
      unawaited(onOpenUrl!(url));
    }
    return openResult;
  }

  @override
  Future<bool> playStrumTone(String strokeType) async => false;

  @override
  Future<bool> isInAppReviewSupported() async => false;

  @override
  Future<bool> requestInAppReview() async => false;
}

void main() {
  test('ignores /favicon.ico and other requests before handling /oauth/callback', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    final driveClient = _FakeDriveBackupClient(completeResult: true);
    final httpClient = HttpClient();
    addTearDown(httpClient.close);

    final statusCodes = <int>[];
    String? callbackBody;
    final bridge = _FakePlatformBridge(
      onOpenUrl: (_) async {
        // Send multiple non-callback requests first; previously server.first
        // threw "Bad state: Stream has already been listened to." on the 2nd.
        for (final path in ['/favicon.ico', '/preconnect']) {
          final req = await httpClient.get('127.0.0.1', port, path);
          final resp = await req.close();
          statusCodes.add(resp.statusCode);
          await resp.drain<void>();
        }
        final cbReq = await httpClient.get(
          '127.0.0.1',
          port,
          '/oauth/callback?code=test-code&state=abc',
        );
        final cbResp = await cbReq.close();
        statusCodes.add(cbResp.statusCode);
        callbackBody = await cbResp.transform(const SystemEncoding().decoder).join();
      },
    );

    final ok = await serveLoopbackDriveOAuth(
      server: server,
      driveClient: driveClient,
      bridge: bridge,
      timeout: const Duration(seconds: 5),
    );

    expect(ok, isTrue);
    expect(statusCodes, [HttpStatus.notFound, HttpStatus.notFound, HttpStatus.ok]);
    expect(callbackBody, contains('Songbook connected to Google Drive'));
    expect(driveClient.completeCalls, 1);
    expect(
      driveClient.receivedRedirectUri,
      'http://127.0.0.1:$port/oauth/callback',
    );
    expect(
      driveClient.receivedCallbackUri?.queryParameters['code'],
      'test-code',
    );
    expect(bridge.openedUrl, contains('accounts.google.com'));
  });

  test('returns false and closes server when deadline expires', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final driveClient = _FakeDriveBackupClient(completeResult: true);
    final bridge = _FakePlatformBridge();

    final ok = await serveLoopbackDriveOAuth(
      server: server,
      driveClient: driveClient,
      bridge: bridge,
      timeout: const Duration(milliseconds: 80),
    );

    expect(ok, isFalse);
    expect(driveClient.completeCalls, 0);
  });

  test('returns false immediately when openExternalUrl fails', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final driveClient = _FakeDriveBackupClient(completeResult: true);
    final bridge = _FakePlatformBridge(openResult: false);

    final ok = await serveLoopbackDriveOAuth(
      server: server,
      driveClient: driveClient,
      bridge: bridge,
      timeout: const Duration(seconds: 5),
    );

    expect(ok, isFalse);
    expect(driveClient.completeCalls, 0);
  });
}
