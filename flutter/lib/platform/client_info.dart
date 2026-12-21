import 'package:flutter/foundation.dart';

import 'client_info_stub.dart'
    if (dart.library.js_interop) 'client_info_web.dart'
    as browser_info;

/// Current Songbook application version.
const String kAppVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '2.0.0',
);

/// Resolves a normalized client platform label for feedback & bug reports:
/// `Android`, `iOS`, `web desktop`, `web Android`, `web iOS` (or native desktop OS).
String detectFeedbackPlatform({
  required bool isWeb,
  required TargetPlatform targetPlatform,
  String? userAgent,
  int? maxTouchPoints,
}) {
  if (isWeb) {
    final ua = (userAgent ?? '').toLowerCase();
    if (ua.contains('android')) {
      return 'web Android';
    }
    if (ua.contains('iphone') ||
        ua.contains('ipad') ||
        ua.contains('ipod') ||
        (ua.contains('macintosh') && (maxTouchPoints ?? 0) > 1)) {
      return 'web iOS';
    }
    return switch (targetPlatform) {
      TargetPlatform.android => 'web Android',
      TargetPlatform.iOS => 'web iOS',
      _ => 'web desktop',
    };
  }
  return switch (targetPlatform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.macOS => 'macOS',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.fuchsia => 'Fuchsia',
  };
}

/// Detects the current runtime platform label.
String detectCurrentPlatform() {
  final info = browser_info.getWebBrowserInfo();
  return detectFeedbackPlatform(
    isWeb: kIsWeb,
    targetPlatform: defaultTargetPlatform,
    userAgent: info.userAgent,
    maxTouchPoints: info.maxTouchPoints,
  );
}

/// Standard non-PII diagnostic metadata attached to feedback and bug reports.
Map<String, Object?> buildClientFeedbackMetadata({
  String appVersion = kAppVersion,
  String? platform,
}) {
  return <String, Object?>{
    'app_version': appVersion,
    'platform': platform ?? detectCurrentPlatform(),
  };
}
