import 'package:web/web.dart' as web;

/// Reads browser user-agent and touch-point count to distinguish
/// `web desktop`, `web Android`, and `web iOS` (including iPadOS Safari).
({String? userAgent, int? maxTouchPoints}) getWebBrowserInfo() {
  try {
    final nav = web.window.navigator;
    return (
      userAgent: nav.userAgent,
      maxTouchPoints: nav.maxTouchPoints,
    );
  } catch (_) {
    return (userAgent: null, maxTouchPoints: null);
  }
}
