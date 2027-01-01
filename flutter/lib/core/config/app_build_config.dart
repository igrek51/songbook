/// Whether this build targets F-Droid / FOSS distribution.
///
/// Automatically `true` when compiled with `--flavor foss` (via Flutter's
/// built-in `FLUTTER_APP_FLAVOR` define) or `--dart-define=FOSS_BUILD=true`.
const bool kIsFossBuild =
    bool.fromEnvironment('FOSS_BUILD') ||
    String.fromEnvironment('FLUTTER_APP_FLAVOR') == 'foss';

/// Default for `AppSettings.refreshCatalogOnStartup`.
///
/// Disabled in FOSS builds so catalog data is never downloaded without
/// explicit user action.
const bool kDefaultRefreshCatalogOnStartup = !kIsFossBuild;
