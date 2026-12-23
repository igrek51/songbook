import 'dart:async';
import 'dart:io';

import '../features/settings/backup_service.dart';
import 'platform_bridge_interface.dart';

Uri? peekWebOAuthCallbackUri() => null;

void clearWebOAuthCallbackFromUrl() {}

Uri? consumeWebOAuthCallbackUri() => null;

bool redirectWebToOAuth(String url) => false;

/// Fixed loopback port registered in Google Cloud Web OAuth Client
/// (`http://127.0.0.1:8765/oauth/callback`).
const int kLinuxLoopbackOAuthPort = 8765;

/// Serves the loopback OAuth callback on an already-bound [server] until
/// `/oauth/callback` completes, [bridge.openExternalUrl] fails, or [timeout]
/// expires (closing [server] to terminate the single-subscription stream).
Future<bool> serveLoopbackDriveOAuth({
  required HttpServer server,
  required DriveBackupClient driveClient,
  required PlatformBridge bridge,
  Duration timeout = const Duration(minutes: 3),
}) async {
  Timer? deadlineTimer;
  var ok = false;
  try {
    final redirectUri = 'http://127.0.0.1:${server.port}/oauth/callback';
    final authUri = await driveClient.beginAuthorization(
      redirectUri: redirectUri,
    );
    final opened = await bridge.openExternalUrl(authUri.toString());
    if (!opened) {
      return false;
    }

    deadlineTimer = Timer(timeout, () {
      unawaited(server.close(force: true));
    });

    await for (final req in server) {
      if (req.uri.path != '/oauth/callback') {
        try {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        } catch (_) {}
        continue;
      }
      deadlineTimer?.cancel();
      deadlineTimer = null;

      final callbackUri = Uri.parse(
        'http://127.0.0.1:${server.port}${req.uri}',
      );
      try {
        ok = await driveClient.completeAuthorizationCallback(callbackUri);
      } catch (_) {
        ok = false;
      }
      try {
        req.response.headers.contentType = ContentType.html;
        req.response.write(
          ok
              ? '<html><body><h2>Songbook connected to Google Drive</h2><p>You can close this tab and return to Songbook.</p></body></html>'
              : '<html><body><h2>Sign-in did not complete</h2><p>Please return to Songbook and try again.</p></body></html>',
        );
        await req.response.close();
      } catch (_) {}
      break;
    }
    return ok;
  } catch (_) {
    return ok;
  } finally {
    deadlineTimer?.cancel();
    try {
      await server.close(force: true);
    } catch (_) {}
  }
}

/// On Linux desktop, binds `127.0.0.1:8765` HTTP callback server,
/// launches the system browser with PKCE, exchanges the code, and shuts down.
Future<bool?> tryLoopbackDriveSignIn({
  required DriveBackupClient driveClient,
  required PlatformBridge bridge,
}) async {
  if (!Platform.isLinux) return null;
  final HttpServer server;
  try {
    server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      kLinuxLoopbackOAuthPort,
    );
  } catch (_) {
    return false;
  }
  return serveLoopbackDriveOAuth(
    server: server,
    driveClient: driveClient,
    bridge: bridge,
  );
}
