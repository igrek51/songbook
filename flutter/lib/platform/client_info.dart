import 'package:flutter/foundation.dart';

import 'client_info_stub.dart'
    if (dart.library.js_interop) 'client_info_web.dart'
    as browser_info;

/// Current Songbook application version.
const String kAppVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '2.0.4',
);

/// Device-local KV key storing the last app version the user has opened.
const String kLastSeenAppVersionKvKey = 'last_seen_app_version';

/// Public URL for the Songbook release changelog.
const String kSongbookChangelogUrl =
    'https://igrek51.github.io/songbook/CHANGELOG/';

/// Returns true when [currentVersion] differs from a previously recorded
/// [lastSeenVersion]. Returns false on initial install (null/empty) so the
/// current version is saved silently and future upgrades trigger the prompt.
bool shouldShowChangelogPrompt({
  required String? lastSeenVersion,
  required String currentVersion,
}) {
  final current = currentVersion.trim();
  if (current.isEmpty) return false;
  final last = lastSeenVersion?.trim();
  if (last == null || last.isEmpty) return false;
  return last != current;
}

/// Git revision (`git describe --tags --always --dirty`) injected at build time.
const String kAppGitDescribe = String.fromEnvironment('APP_GIT_DESCRIBE');

/// UTC build timestamp injected at build time.
const String kAppBuildTime = String.fromEnvironment('APP_BUILD_TIME');

/// Formats injected build metadata (`git describe` and build timestamp).
/// Returns an empty string when neither value was provided at build time.
String formatAppBuildInfo({
  String gitDescribe = kAppGitDescribe,
  String buildTime = kAppBuildTime,
}) {
  final parts = <String>[
    if (gitDescribe.trim().isNotEmpty) gitDescribe.trim(),
    if (buildTime.trim().isNotEmpty) buildTime.trim(),
  ];
  return parts.join(' · ');
}

/// Formats the full version string, appending build metadata when available.
String formatFullAppVersion({
  String appVersion = kAppVersion,
  String gitDescribe = kAppGitDescribe,
  String buildTime = kAppBuildTime,
}) {
  final buildInfo = formatAppBuildInfo(
    gitDescribe: gitDescribe,
    buildTime: buildTime,
  );
  if (buildInfo.isEmpty) return appVersion;
  return '$appVersion ($buildInfo)';
}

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

/// Detected browser/platform target for "Install as a Web App" instructions.
enum WebInstallTarget {
  androidFirefox,
  androidChrome,
  androidOther,
  iosSafari,
  iosOther,
  desktopChrome,
  desktopFirefox,
  desktopSafari,
  desktopOther,
}

/// Detects the browser and OS combination for PWA installation instructions.
WebInstallTarget detectWebInstallTarget({
  required TargetPlatform targetPlatform,
  String? userAgent,
  int? maxTouchPoints,
}) {
  final ua = (userAgent ?? '').toLowerCase();
  final isAndroid =
      ua.contains('android') ||
      (ua.isEmpty && targetPlatform == TargetPlatform.android);
  final isIos =
      ua.contains('iphone') ||
      ua.contains('ipad') ||
      ua.contains('ipod') ||
      (ua.contains('macintosh') && (maxTouchPoints ?? 0) > 1) ||
      (ua.isEmpty && targetPlatform == TargetPlatform.iOS);

  final isFirefox = ua.contains('firefox') || ua.contains('fxios');
  final isEdge =
      ua.contains('edg/') || ua.contains('edga/') || ua.contains('edgios/');
  final isOpera =
      ua.contains('opr/') || ua.contains('opt/') || ua.contains('opios/');
  final isSamsung = ua.contains('samsungbrowser/');
  final isChrome =
      (ua.contains('chrome/') || ua.contains('crios/')) &&
      !isEdge &&
      !isOpera &&
      !isSamsung;
  final isSafari =
      ua.contains('safari/') &&
      !ua.contains('chrome/') &&
      !ua.contains('crios/') &&
      !isFirefox &&
      !isEdge &&
      !isOpera &&
      !isSamsung;

  if (isAndroid) {
    if (isFirefox) return WebInstallTarget.androidFirefox;
    if (isChrome || isEdge) return WebInstallTarget.androidChrome;
    return WebInstallTarget.androidOther;
  }
  if (isIos) {
    if (isSafari) return WebInstallTarget.iosSafari;
    return WebInstallTarget.iosOther;
  }
  if (isFirefox) return WebInstallTarget.desktopFirefox;
  if (isChrome || isEdge) return WebInstallTarget.desktopChrome;
  if (isSafari) return WebInstallTarget.desktopSafari;
  return WebInstallTarget.desktopOther;
}

/// Detects the current browser/OS PWA install target.
WebInstallTarget detectCurrentWebInstallTarget() {
  final info = browser_info.getWebBrowserInfo();
  return detectWebInstallTarget(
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
