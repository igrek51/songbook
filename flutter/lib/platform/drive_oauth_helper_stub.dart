import '../features/settings/backup_service.dart';
import 'platform_bridge_interface.dart';

/// Reads a pending OAuth `?code=...` callback URI on Web without mutating URL.
Uri? peekWebOAuthCallbackUri() => null;

/// Clears OAuth query parameters from the browser address bar on Web.
void clearWebOAuthCallbackFromUrl() {}

/// Reads and clears a pending OAuth `?code=...` callback URI on Web, or `null`.
Uri? consumeWebOAuthCallbackUri() => null;

/// Redirects the current browser tab to [url] on Web (returns `false` on native).
bool redirectWebToOAuth(String url) => false;

/// Runs a desktop loopback OAuth flow if supported on this platform.
/// Returns `true` if signed in via loopback, `null` if platform should use
/// standard browser redirect flow.
Future<bool?> tryLoopbackDriveSignIn({
  required DriveBackupClient driveClient,
  required PlatformBridge bridge,
}) async => null;
