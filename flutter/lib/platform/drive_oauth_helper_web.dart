import 'package:web/web.dart' as web;

import '../features/settings/backup_service.dart';
import 'platform_bridge_interface.dart';

Uri? consumeWebOAuthCallbackUri() {
  try {
    final uri = Uri.tryParse(web.window.location.href);
    if (uri == null || !uri.queryParameters.containsKey('code')) {
      return null;
    }
    final cleaned = uri.replace(queryParameters: const <String, String>{});
    web.window.history.replaceState(null, '', cleaned.toString());
    return uri;
  } catch (_) {
    return null;
  }
}

bool redirectWebToOAuth(String url) {
  try {
    web.window.location.assign(url);
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool?> tryLoopbackDriveSignIn({
  required DriveBackupClient driveClient,
  required PlatformBridge bridge,
}) async => null;
