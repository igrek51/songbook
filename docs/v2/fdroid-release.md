# F-Droid Release & Play Store Guide

## 1. F-Droid Compliance Status

Run the automated compliance check anytime before tagging a release:

```bash
make fdroid-check
```

Test-build the FOSS flavor locally:

```bash
make apk-foss-release
```

Verified guarantees:
- Application ID: `igrek.songbook` (`play` and `foss` flavors in `flutter/android/app/build.gradle.kts`)
- License: **GPL-3.0-or-later** (`LICENSE`)
- Zero proprietary libraries in the `foss` flavor (no Firebase, Crashlytics, AdMob, Google Play Billing, or Google Play Services SDKs; `com.google.android.play:review-ktx:2.0.2` is scoped strictly to `playImplementation`)
- Bundled FOSS fonts only (`Roboto`, `RobotoMono`, `NotoSerif`)
- Optional Google Drive sync uses pure OAuth2 PKCE + REST and is automatically hidden when `GOOGLE_DRIVE_CLIENT_ID` is not supplied at build time (so F-Droid builds remain 100% self-contained)
- Fastlane metadata provided in `fastlane/metadata/android/en-US/` (including `images/icon.png` 512x512) and `fastlane/metadata/android/pl-PL/`
- Release version tags use plain semver without a `v` prefix (e.g. `2.1.0`) and consecutive `versionCode` numbers in `flutter/pubspec.yaml` (e.g. `2006`, `2007`)

## 2. F-Droid Recipe (`metadata/igrek.songbook.yml`)

The ready-to-copy recipe is stored at [metadata/igrek.songbook.yml](../../metadata/igrek.songbook.yml). Open a Merge Request against `fdroid/fdroiddata` adding that file:

```yaml
Categories:
  - Multimedia
License: GPL-3.0-or-later
AuthorName: igrek51
SourceCode: https://github.com/igrek51/songbook
IssueTracker: https://github.com/igrek51/songbook/issues
Changelog: https://github.com/igrek51/songbook/blob/master/docs/pages/CHANGELOG.md

AutoName: Songbook

RepoType: git
Repo: https://github.com/igrek51/songbook.git

Builds:
  - versionName: 2.1.0
    versionCode: 2006
    commit: 2.1.0
    subdir: flutter
    srclibs:
      - flutter@3.50.3
    prebuild:
      - export PUB_CACHE=$(pwd)/.pub-cache
      - sed -i '/com.google.android.play:review-ktx/d' android/app/build.gradle.kts
      - $$flutter$$/bin/flutter config --no-analytics
      - $$flutter$$/bin/flutter pub get
    scandelete:
      - .pub-cache
    build:
      - export PUB_CACHE=$(pwd)/.pub-cache
      - $$flutter$$/bin/flutter build apk --release --flavor foss --no-tree-shake-icons --dart-define=APP_VERSION=$$VERSION$$ --dart-define=APP_GIT_DESCRIBE=$$VERSION$$
    output: build/app/outputs/flutter-apk/app-foss-release.apk

AutoUpdateMode: Version
UpdateCheckMode: Tags
CurrentVersion: 2.1.0
CurrentVersionCode: 2006
```

Notes:
- `--flavor foss` builds `flutter/build/app/outputs/flutter-apk/app-foss-release.apk` without Play In-App Review.
- The `prebuild` `sed` strips the `playImplementation` line from `android/app/build.gradle.kts` so F-Droid's static scanner does not flag `com.google.android.play:review-ktx`.
- `--dart-define=APP_VERSION=$$VERSION$$` is required because `kAppVersion` in `flutter/lib/platform/client_info.dart` defaults to `'dev'` when unset.
- Adjust `srclibs: flutter@...` to match the exact Flutter tag available in `fdroid/fdroiddata`'s `srclibs/flutter.yml`.
- Optional per-release F-Droid changelogs can be placed at `fastlane/metadata/android/{en-US,pl-PL}/changelogs/<versionCode>.txt`.

## 3. Android Release Signing (Local, Never Committed)

`flutter/android/app/build.gradle.kts` automatically loads `flutter/android/key.properties` or falls back to root `.keystore.properties` (both gitignored), and falls back cleanly to debug signing for unsigned F-Droid / local dev builds:

```properties
storeFile=/absolute/path/to/songbook.jks
storePassword=...
keyAlias=...
keyPassword=...
```

Note: by default, F-Droid signs APKs with its own key, so users cannot cross-upgrade in place between Google Play and F-Droid installs of `igrek.songbook`. Use reproducible builds with `AllowedAPKSigningKeys` if you want F-Droid to distribute your own signed APK.

## 4. Play Store Notes

1. `applicationId` is already `igrek.songbook` and release builds use consecutive `versionCode` values (`2000+`).
2. Google Play Console declarations:
   - **Ads:** No, my app does not contain ads.
   - **In-app purchases:** None.
   - **Data safety:** Remove Crashlytics/Analytics disclosures.
3. Keep `ANDROID_APP_LINK_SHA256_CERT_FINGERPRINTS` set on `songbook-api` so `https://songbook.igrek.dev/.well-known/assetlinks.json` verifies App Links for the release signing certificate.
