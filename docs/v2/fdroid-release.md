# F-Droid Release & Play Store Cutover Guide

## 1. F-Droid Compliance Status

Run the automated compliance check anytime before tagging a release:

```bash
make fl-fdroid-check
```

Verified guarantees:
- License: **GPL-3.0-or-later** (`LICENSE`)
- Zero proprietary libraries (no Firebase, Crashlytics, AdMob, Google Play Billing, or Google Play Services SDKs)
- Bundled FOSS fonts only (`Roboto`, `RobotoMono`, `NotoSerif`)
- Optional Google Drive sync uses pure OAuth2 PKCE + REST and is automatically hidden when `GOOGLE_DRIVE_CLIENT_ID` is not supplied at build time (so F-Droid builds remain 100% self-contained)
- Fastlane metadata provided in `fastlane/metadata/android/en-US/` and `fastlane/metadata/android/pl-PL/`

## 2. Draft F-Droid Recipe (`metadata/igrek.songbook.yml`)

Once `applicationId` is switched from `dev.igrek.songbook` to `igrek.songbook` and the release tag (e.g. `v2.0.0`) is pushed to the public GitHub repository, open a Merge Request against `fdroid/fdroiddata` with:

```yaml
Categories:
  - Multimedia
License: GPL-3.0-or-later
AuthorName: igrek51
SourceCode: https://github.com/igrek51/songbook
IssueTracker: https://github.com/igrek51/songbook/issues
Changelog: https://github.com/igrek51/songbook/releases

AutoName: Songbook

RepoType: git
Repo: https://github.com/igrek51/songbook.git

Builds:
  - versionName: 2.0.0
    versionCode: 1
    commit: v2.0.0
    subdir: flutter/android/app
    output: ../../build/app/outputs/flutter-apk/app-release.apk
    srclibs:
      - flutter@3.50.3
    rm:
      - app/
    build:
      - $$flutter$$/bin/flutter config --no-analytics
      - $$flutter$$/bin/flutter pub get
      - $$flutter$$/bin/flutter build apk --release --no-tree-shake-icons

AutoUpdateMode: Version v%v
UpdateCheckMode: Tags
CurrentVersion: 2.0.0
CurrentVersionCode: 1
```

## 3. Android Release Signing (Local, Never Committed)

`flutter/android/app/build.gradle.kts` automatically loads `flutter/android/key.properties` when present (and falls back cleanly to debug signing for unsigned F-Droid / local dev builds). Create `flutter/android/key.properties` locally (already gitignored):

```properties
storeFile=/absolute/path/to/songbook.jks
storePassword=...
keyAlias=...
keyPassword=...
```

## 4. Final Play Store Cutover Checklist (When Ready to Ship)

1. Rehearse migration with real production Android v1 `songbook-backup-*.bak` + `device.1.json`.
2. Switch `applicationId` in `flutter/android/app/build.gradle.kts` from `dev.igrek.songbook` to `igrek.songbook` and bump `versionCode` above the last v1 Play Store build.
3. Update Google Play Console declarations:
   - **Ads:** No, my app does not contain ads.
   - **In-app purchases:** None.
   - **Data safety:** Remove Crashlytics/Analytics disclosures.
4. Set `ANDROID_APP_LINK_SHA256_CERT_FINGERPRINTS` on `songbook-api` so `https://songbook.igrek.dev/.well-known/assetlinks.json` verifies App Links for the release signing certificate.
