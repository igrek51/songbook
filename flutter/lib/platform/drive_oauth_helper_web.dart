import 'package:web/web.dart' as web;

import '../features/settings/backup_service.dart';
import 'platform_bridge_interface.dart';

Uri? peekWebOAuthCallbackUri() {
  try {
    final uri = Uri.tryParse(web.window.location.href);
    if (uri == null || !uri.queryParameters.containsKey('code')) {
      return null;
    }
    return uri;
  } catch (_) {
    return null;
  }
}

void clearWebOAuthCallbackFromUrl() {
  try {
    final uri = Uri.tryParse(web.window.location.href);
    if (uri == null || !uri.hasQuery) return;
    final remaining = Map<String, String>.of(uri.queryParameters)
      ..remove('code')
      ..remove('state')
      ..remove('scope')
      ..remove('authuser')
      ..remove('prompt')
      ..remove('error');
    final cleaned = Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
      queryParameters: remaining.isEmpty ? null : remaining,
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
    );
    web.window.history.replaceState(null, '', cleaned.toString());
  } catch (_) {}
}

Uri? consumeWebOAuthCallbackUri() {
  final uri = peekWebOAuthCallbackUri();
  if (uri == null) return null;
  clearWebOAuthCallbackFromUrl();
  return uri;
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
