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

/// On Linux desktop, binds `127.0.0.1:8765` HTTP callback server,
/// launches the system browser with PKCE, exchanges the code, and shuts down.
Future<bool?> tryLoopbackDriveSignIn({
  required DriveBackupClient driveClient,
  required PlatformBridge bridge,
}) async {
  if (!Platform.isLinux) return null;
  HttpServer? server;
  try {
    server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      kLinuxLoopbackOAuthPort,
    );
    final redirectUri = 'http://127.0.0.1:${server.port}/oauth/callback';
    final authUri = await driveClient.beginAuthorization(
      redirectUri: redirectUri,
    );
    final opened = await bridge.openExternalUrl(authUri.toString());
    if (!opened) {
      await server.close(force: true);
      return false;
    }

    final deadline = DateTime.now().add(const Duration(minutes: 3));
    var ok = false;
    while (true) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        break;
      }
      final req = await server.first.timeout(remaining);
      if (req.uri.path != '/oauth/callback') {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        continue;
      }
      final callbackUri = Uri.parse(
        'http://127.0.0.1:${server.port}${req.uri}',
      );
      try {
        ok = await driveClient.completeAuthorizationCallback(callbackUri);
      } catch (_) {
        ok = false;
      }
      req.response.headers.contentType = ContentType.html;
      req.response.write(
        ok
            ? '<html><body><h2>Songbook connected to Google Drive</h2><p>You can close this tab and return to Songbook.</p></body></html>'
            : '<html><body><h2>Sign-in did not complete</h2><p>Please return to Songbook and try again.</p></body></html>',
      );
      await req.response.close();
      break;
    }
    await server.close(force: true);
    return ok;
  } catch (_) {
    await server?.close(force: true);
    return false;
  }
}
