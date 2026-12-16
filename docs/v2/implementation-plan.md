# Songbook v2 - Implementation Plan

> **Status:** Core Implementation Complete (Phases 0-9 + v1 Parity + Unified Drive Sync Done; Phase 10 Cutover & Google OAuth Setup Pending)
> **Scope:** Flutter rewrite in `flutter/`, integration with `songbook-api` v2 (`https://songbook.igrek.dev/api/v2`), PWA deployment at `https://songbook.igrek.dev/app/`, v1 -> v2 user data migration, cleanup/debloating, and new v2 features.
> **Design Principle:** Prioritize minimalism, low maintenance, zero proprietary lock-in (F-Droid friendly), fast agent/human verifiability (Web + Linux + unit/golden tests first), and clear, natural UI copy & modern Material 3 UX.

---

## 0. Current Status: Done vs Left to Do

### Done
- [x] **Phase 0 - Foundation, Tooling & App Shell:** `flutter/` project (`dev.igrek.songbook`), bundled FOSS fonts (`Roboto`, `RobotoMono`, `NotoSerif`), `AGENTS.md`, `Makefile` (`fl-*` targets), GitHub Actions CI, Linux 450x800 dev window (`Ctrl+Shift+W`), screenshot & golden test harness, responsive Material 3 shell (5 tabs + drawer, Dark/Light/AMOLED Pure Black themes).
- [x] **Phase 1 - Data Layer, Persistence & v1 Migration:** Drift SQLite/WASM `CatalogStore` & `UserDataStore`, debounced safe writes, `SecureKvStore` device identity (`X-Songbook-Device-Id`), `LegacyV1Migrator` + AES/GZIP `.bak` decoder + synthetic v1 fixture tests, automatic one-time Android v1 directory startup migration (`LegacyV1AutoMigrator`).
- [x] **Phase 2 - API v2 Client & Offline Catalog Sync:** `Dio` API v2 client with error handling (`410`, `429`), bundled gzipped offline seed (`assets/seed/catalog.json.gz`), incremental revision-cursor sync + silent startup background sync, legacy numeric public ID -> UUID remapping.
- [x] **Phase 3 - Pure-Dart Chord Engine & Tabs:** 6 chord notations, parser, transposer, key detector, notation converter, all 5 display styles, word/double-line wrapper, `{section:tab}` / `{sot}` monospace non-wrapping guitar tabs.
- [x] **Phase 4 - Catalog Discovery, Library & Playlists:** `Top` (with Continue last song bar), `Search` (diacritics, relevance, lyrics, tabs/strumming/language/key/tag filters), `Artists` (M2M grouping + count pills), `Latest`, `Favourites`, `History`, `Playlists` (playlist & song drag-and-drop reorder, fill screen), Random Song, Song Info (with YouTube search link).
- [x] **Phase 5 - Song Preview, Autoscroll, Vector Diagrams & Strumming:** `CustomPainter` canvas with pinch-to-zoom (debounced persistence), horizontal swipe (playlist prev/next or random), fullscreen, customizable top bar, multi-version switcher, titled docked Transpose/Autoscroll/SongCast panels, Quick Settings modal, 5-state eye-focus autoscroll (`autoscrollAutostart`, `autoscrollForwardNextSong`, per-song speed metadata), vector fretboard & piano diagrams, expanded 192-chord Ukulele & Mandolin tables, Chord Browser & interactive Guitar/Ukulele/Mandolin Chord Detector, strumming pattern bar with Web Audio + Android `AudioTrack` synthesized tones.
- [x] **Phase 6 - Custom Songs, Editor, PDF Import, AI Helper & Unified CrossTrack:** Folder file-manager, 10-snapshot rolling local version history with diff & restore, Song Editor (manual-typing Undo/Redo, metadata dirty tracking, artist autocomplete, all 11 chord tools, `[` splitter, `<`/`>` cursor buttons, live preview/desktop split-pane, `PopScope` guard), pure-Dart PDF text extractor + `.txt`/`.cho`/`.chordpro`/`.json` import & `.txt` file export, interactive "Every Breath You Take" tutorial, AI Helper (Smart Prompt Builder + BYOK Gemini), unified Google Drive per-song LWW CRDT sync with tombstones (`localTrash`, `deletedPlaylists`, `deletedFavourites`), debounced auto-sync, inline "Sync now", plus optional 24h Guest Code Sync (`/api/v2/editor` + `?crosstrack=` deep-link).
- [x] **Phase 7 - Sharing, SongCast v2 & Slides Mode:** Unified 30-day `/api/v2/shares` for songs & playlists + native Android/Web share sheet + legacy `/song?d=` decoder, raw WebSocket SongCast v2 with backoff/heartbeat/resync/404 handling, shared playlist queue, member chips + Promote to Presenter, `/cast/rejoin`, foreground lifecycle resync, Account nickname default, and full Presenter/Spectator Slides mode (`SLIDES_1/2/4/8`).
- [x] **Phase 8 - Account, Feedback Inbox, Proposals, Backups, Settings, Admin & i18n:** Device account nickname & GDPR delete, 2-way Feedback Inbox with startup unread badge, My Proposals with line diff, Portable JSON + v1 `.bak` + SAF/Linux local folder auto-backup, Google Drive OAuth2 PKCE + `appProperties`-tagged folder/file discovery + Live Drive `.txt` Song Editor, searchable 6-category Settings (`homeScreen`, `trimWhitespaces`, `swipeToRandomizeAgain`, `appLanguage`), English & Polish UI localization (`AppStrings` + `flutter_localizations` + first-run locale chord notation), hidden-until-signed-in 3-tab Admin Panel (full catalog song editor/delete, context-menu shortcut, feedback status filters), safe `SecretCommander` + in-memory `logs` viewer, About Changelog link.
- [x] **Phase 9 - Platform Hooks, PWA, Android TV & F-Droid Prep:** Zero-plugin Kotlin `MainActivity.kt` (Wake lock, Volume Up/Down, Headset `MediaSession`, App Links, SAF folder, file open/save, `ACTION_SEND`, `ACTION_VIEW`, `AudioTrack` strumming), Web Wake Lock / Blob I/O / non-persistent storage reminder banner, Android TV `LEANBACK_LAUNCHER` + banner, Desktop/Web/TV keyboard shortcuts + `?` cheatsheet, adaptive/monochrome Android launcher icon, Fastlane `en-US` + `pl-PL` metadata + 6 screenshots + `make fl-fdroid-check`, and `make fl-web-sync-api`.
- [x] **MVP Backend Additions (`songbook-api`):** `B0` (`/app/` static PWA mount + `/.well-known/assetlinks.json`), `B1` (`/c/{short_id}` room redirect + WebSocket cross-thread safety fix), `B2` (`send_slack_digest` daily Slack digest command), and `B6` (stateless `/api/v2/drive/oauth/{config,exchange,refresh}` OAuth proxy).
- [x] **Automated Test Suites:** 139 Flutter unit/widget/golden tests passing, 72 backend pytest tests passing, `dart analyze --fatal-infos` clean, F-Droid compliance check passing.

### Left to Do
- [ ] **Deploy Latest Updates (API + Web PWA + Android APK):**
  - Run `make fl-web-sync-api` and `make -C ../songbook-api deploy` to ship the latest Flutter parity features, EN/PL localization, Slides mode, PDF import, unified Drive sync, and `/api/v2/drive/oauth/*` endpoints to `https://songbook.igrek.dev/app/` (keeping `/ui/` and existing database untouched).
  - Install updated release APK on test Android device (`make fl-android-run`) for manual verification.
- [ ] **Google Cloud OAuth 2.0 Client Setup (Activate Live Google Drive Sync):**
  - Configure Google Cloud Console OAuth Consent Screen with `https://www.googleapis.com/auth/drive.file` (non-sensitive scope, no paid CASA audit needed), homepage `https://songbook.igrek.dev`, and privacy policy URL; publish from *Testing* to **Production** (so refresh tokens do not expire after 7 days).
  - Create a **Web application** OAuth 2.0 Client ID with authorized redirect URIs: `https://songbook.igrek.dev/app/` (plus `http://127.0.0.1` / `http://localhost` for Linux desktop dev).
  - Set `GOOGLE_DRIVE_CLIENT_ID` and `GOOGLE_DRIVE_CLIENT_SECRET` in `songbook-api`'s environment on production server and recreate the container.
  - Smoke-test Google Drive sign-in, debounced auto-sync, "Sync now", folder move/rename resilience, and Live Drive `.txt` editing across Web PWA and Android.
- [ ] **Production Admin & Operations Setup:**
  - Create scoped production admin token on production server (`manage.py create_admin_token`).
  - Optionally configure `SLACK_WEBHOOK_URL` and schedule daily evening `send_slack_digest` cron job on production server.
- [ ] **Phase 10.1 - Real Production v1 Migration Rehearsal:**
  - Run automated + manual migration checks against real user Android v1 `songbook-backup-*.bak` and `device.1.json` files, and verify side-by-side on Android before replacing v1.
- [ ] **Phase 10.2 - Package Switch, Play Store & F-Droid Release:**
  - Switch Android `applicationId` from `dev.igrek.songbook` to `igrek.songbook` (signed with existing release keystore for seamless Play Store upgrade).
  - Update Google Play Console declarations (**No ads**, **No in-app purchases**, updated Data Safety form with zero Crashlytics/Analytics).
  - Submit F-Droid build recipe (`fdroiddata`) using prepared `fastlane/metadata/android/` and `scripts/fdroid_check.py`.
- [ ] **Phase 10.3 - Legacy UI & Backend Decommissioning:**
  - Once Flutter PWA & Android v2 adoption stabilizes, remove legacy React `/ui/*` editor/cast templates from `songbook-api` and decommission `chords.igrek.dev`, `antechamber.igrek.dev`, and `feedback.igrek.dev`.
- [ ] **Post-MVP Roadmap (Deferred / Optional):**
  - `B3` Public Incubator & proposal remarks/comments.
  - `B4` Top Uploaders leaderboard.
  - `B5` Community Top Songs voting + admin `rank_modifier`.
  - `B8` Songs Portal (Web SSR/SEO pages at `/songs/{id}`).
  - Optional UX extras: "My Shares" revocation list UI, Android `ACTION_SEND` / `.txt` `ACTION_VIEW` intent filters, Linux desktop file chooser dialog.

---

## 1. Research Summary & Key Findings

### 1.1 Existing Android App
- **Scale:** 301 Kotlin/Java files, 23 screens (`LayoutController`), ~50 unit tests heavily covering the chord engine (`chords/`) and editor transforms (`editor/`).
- **Persistence (critical for migration):** Uses **zero `SharedPreferences`**. Everything is stored as compact UTF-8 JSON (`kotlinx.serialization`) in `appFilesDir` (with `.write.bak` mirror files):
  - `customsongs.1.json`, `favourites.1.json`, `playlist.1.json`, `history.1.json`, `transpose.1.json`, `preferences.1.json`, `exclusion.2.json`, `unlocked.1.json`, `songtweak.1.json`, `device.1.json`, plus read-only `songs.2.sqlite`.
  - **Public song ID caveat:** `favourites`, `playlist`, `history`, `transpose`, and `songtweak` reference public songs by legacy integer ID string (e.g. `"42"`). API v2 uses UUIDs with a `legacy_id` field — the migrator must remap numeric public IDs to UUIDs using `legacy_id`.
  - **Device ID caveat:** `device.1.json:uid` (32-hex UUID) is the active ID used by Editor Sync and SongCast (not `preferences.1.json:deviceId`). Must be preserved as `X-Songbook-Device-Id`.
  - **Legacy `.bak` format:** `CompositeBackup` JSON wrapping 8 base64 strings, each `GZIP` → `AES-128-CBC` (fixed key/IV in `BackupEncoder.kt`). Legacy Drive backups live in hidden `appDataFolder`.
- **Legacy features to strip completely:** AdMob (`play-services-ads`), Google Play Billing (`billing-ktx`), Firebase Analytics & Crashlytics, legacy Bluetooth P2P rooms (`room/`), SQLite DB dump updater (`chords.igrek.dev/api/v5/songs_db`), locked songs (`unlocked.1.json`), legacy hardcoded admin token, legacy `feedback.igrek.dev` / `antechamber.igrek.dev`, and hardcoded 550-line Android view-ID focus traversers.

### 1.2 Backend API v2 (`songbook-api`, live `2.2.0`)
- Live at `https://songbook.igrek.dev/api/v2` with CORS `allow_origins=["*"]` (Web-ready out of the box).
- Already implemented:
  - `/api/v2/catalog`: `manifest`, paginated `songs` (with filters), `changes` (monotonic `revision` cursor, `410 resync_required`), `artists`, `facets`. Multi-version `Song` + `SongVersion` + extensible `metadata` JSON.
  - `/api/v2/accounts`: Passwordless device-UUID account (`X-Songbook-Device-Id`), `display_name`, owned lists, full account hard-delete.
  - `/api/v2/shares`: Unified short-ID share links (`https://songbook.igrek.dev/s/{short_id}`) for songs and playlists (currently max **30 days** TTL).
  - `/api/v2/cast`: Full cast session + shared playlist queue (`select`/`next`/`previous`) + **raw WebSocket already live** at `/api/v2/cast/{short_id}/events/ws` (JSON `{type, data}`, 10s ping — no Socket.IO needed!).
  - `/api/v2/proposals`: Submit & read own proposals (`original_song_id` supported).
  - `/api/v2/feedback`: Two-way threads (`open`/`answered`/`closed`), unread counts, hard-delete, 90-day purge.
  - `/api/v2/editor`: 24h temporary LWW session aliases (single-version custom songs, Unix-second timestamps).
  - `/api/v2/admin`: Scoped DB-backed `X-Auth-Token` for songs, artists, proposals, feedback.
- **Backend extensions** (cataloged in [Section 5](#5-backend-extensions-songbook-api)): MVP includes Cast room deep-link route `/c/{short_id}`, Feedback Slack daily digest, and serving/linking the PWA at `https://songbook.igrek.dev/app/` (with legacy `/ui/*` pointing to it where applicable). Post-MVP milestone covers public incubator listing, proposal remarks/comments, uploader leaderboard, community song voting, and Songs Portal SEO. Share TTL stays at **30 days**; permanent cross-device backup/sync stays client-owned (Drive/local) with no extra persistent server storage.

### 1.3 Local Environment & Reference Patterns
- Local toolchain ready: **Flutter 3.50.1 / Dart 3.14.0**, Chrome (Web), Linux Desktop, Android SDK 36 (minor `flutter doctor` note: duplicate `adb` + accept licenses).
- Flutter reference patterns worth adopting: concise `AGENTS.md`, `Makefile` targets (`run-linux`, `build-web`, `build-apk`, `web-serve`), `window_manager` 450×800 phone window on Linux, clean `*_native.dart` / `*_web.dart` conditional imports, `idb_shim` / SAF user-accessible folder backup pattern.

---

## 2. Target Architecture & Minimal Tech Stack

### 2.1 Directory Layout (`flutter/`)
Old Android app remains untouched in `app/`. New Flutter app lives in `flutter/` with temporary Android package `dev.igrek.songbook` (swapped back to `igrek.songbook` only at final release cutover).

```text
flutter/
  lib/
    main.dart
    app/                        # App bootstrap, theme, router, DI overrides
    core/
      api/                      # Dio client, X-Songbook-Device-Id / X-Auth-Token interceptors, DTOs
      chords/                   # Pure Dart chord engine (zero Flutter UI deps — 100% unit-testable)
        syntax/                 # 6 notations, suffixes, scales, falseFriends
        parser/                 # LyricsExtractor, ChordParser, tab section parser
        transpose/              # Transposer, KeyDetector
        arranger/               # Display styles, line wrapping (via abstract TextMeasurer)
        diagram/                # Guitar/Ukulele/Mandolin voicings, Piano intervals, reverse detector
        editor_tools/           # All 11 transforms, reformat, validate, chord marker
      models/                   # Song, SongVersion, CustomSong, Playlist, CastSession, Settings
      storage/                  # CatalogStore, UserDataStore, MigrationService, BackupCodec
    features/
      catalog/                  # Top, Search, Artists, Latest, Favourites, History, Playlists, Random
      preview/                  # CustomPainter lyrics canvas, autoscroll, quick panels, diagrams, strumming
      editor/                   # Custom songs list (folders), editor screen, toolbar, version history, tutorial
      cast/                     # Room menu, lobby, raw WS client, shared playlist queue, slides
      account/                  # Profile/nickname, Feedback inbox, Proposals/Incubator, Shares, Backup/Sync
      settings/                 # Hierarchical Material 3 settings screens
      admin/                    # Admin dashboard (proposals diff/review, songs/artists CRUD, feedback replies)
      secret/                   # Safe secret commands + in-app log viewer
    platform/                   # Platform interfaces + conditional native/web implementations
      wake_lock.dart
      media_buttons.dart        # Android Kotlin MethodChannel (volume + headset/media keys)
      deep_links.dart           # app_links + web URL routing
      file_io.dart              # File picker, SAF folder backup, web download/upload
      secure_kv.dart            # Device ID & admin token storage
      window_setup.dart         # Linux 450x800 dev window
      drive_client.dart         # Optional pure-OAuth2 Google Drive REST client (no Play Services)
  android/                      # Kotlin-only native code, package dev.igrek.songbook, Leanback ready
  web/                          # PWA manifest, icons, service worker, iOS meta tags
  linux/                        # Dev desktop runner
  test/                         # Unit tests, migration tests (real v1 fixtures), widget & golden screenshot tests
  integration_test/             # Optional end-to-end flows
```

### 2.2 Minimal, Low-Maintenance Package Choices
| Concern | Recommended Package | Why (Minimalism & Cross-Platform) |
|---|---|---|
| State & DI | `flutter_riverpod` (manual providers, **skip** `riverpod_generator` unless needed) | Clean testable DI overrides without build_runner boilerplate; simple `NotifierProvider` / `AsyncNotifierProvider`. |
| Navigation & Deep Links | `go_router` + `app_links` | First-class Web URLs (`/s/:id`, `/cast/:id`, `/song/:id`), stateful bottom-tab shell (`StatefulShellRoute.indexedStack` preserves scroll!), Android App Links. |
| HTTP & WebSocket | `dio` + `web_socket_channel` | Single lightweight HTTP client + raw WebSocket for SongCast v2 (eliminates Socket.IO entirely). |
| JSON Models | `json_serializable` (or plain Dart `fromJson`/`toJson` — minimal codegen) | Avoids heavy OpenAPI generator drift; schema is small (~25 DTOs) and stable. |
| Local Storage | `drift` + `drift_flutter` (SQLite on Android/Linux, WASM/IndexedDB on Web) behind `CatalogStore` / `UserDataStore` interfaces | **One** schema, **one** query layer, atomic transactions, FTS/indexing across all platforms (fallback: `idb_shim` JSON store on Web if WASM headers are inconvenient). |
| Secure Storage | `flutter_secure_storage` (Android/Linux) + Web `localStorage`/WebCrypto + backup warning | Keeps `X-Songbook-Device-Id` and `X-Auth-Token` out of plain logs/URLs. |
| Fonts (FOSS) | Bundled open-license fonts (`Roboto`, `Noto Serif`, `Roboto Mono` — OFL/Apache) | Identical metrics across Web, Android, Linux, iOS PWA; F-Droid compliant. |
| Platform Plugins | `wakelock_plus`, `file_picker`, `share_plus`, `window_manager`, `url_launcher`, `encrypt` (legacy `.bak` decrypt only), `archive` (GZIP), `protobuf` (legacy `/song?d=` decode only) | Zero Google Play Services / Firebase / AdMob / Billing dependencies. |
| Audio (Strumming) | `just_audio` or lightweight WebAudio/bundled short percussive WAV/OGG clicks | Tiny, offline, FOSS; avoids heavy MIDI/synth deps. |

### 2.3 F-Droid Compliance Checklist (Built-In From Day 1)
To publish on F-Droid without friction:
1. **License:** Keep GPL-3.0, ensure all bundled assets/fonts use F-Droid-approved FOSS licenses (Apache-2.0 / SIL OFL).
2. **Zero proprietary SDKs:** No `com.google.gms.*`, no Firebase, no AdMob, no Google Play Billing, no `google_sign_in` Android Play Services SDK. (Google Drive, if enabled, uses standard OAuth2 PKCE + system browser + Google Drive HTTP REST API via `dio`.)
3. **No binary blobs / secrets in git:** No `.jks` keystores, no `.keystore.properties`, no `google-services.json` in `flutter/`.
4. **Reproducible builds:** Pin Flutter version (`.fvmrc` or `Makefile` / `pubspec.lock`), no closed-source Gradle repos, clean `flutter/android/app/build.gradle.kts`.
5. **Fastlane metadata:** Add `fastlane/metadata/android/en-US/` and `pl-PL/` (title, short/full description, changelogs, screenshots) when approaching release.

### 2.4 UI Copy, Phrasing & Confirmed UX Decisions
- **Improve phrasing across UI strings and docs:** Do not blindly copy legacy Android v1 wording when it sounds awkward, verbose, or overly technical. Write concise, natural, action-oriented labels, clear empty states, and consistent terminology (e.g., *CrossTrack*, *My Songs*, *Song Info*, *SongCast*). Never expose internal developer/phase jargon in user-facing UI.
- **Thoughtful modern UX upgrades:** Where it makes sense and stays minimal, improve flows for Material 3 and multi-device ergonomics (responsive mobile `NavigationBar` / desktop `NavigationRail`, clear panel titles, helpful empty states with icons and next actions, tactile feedback, and keyboard shortcuts on Web/Desktop).
- **Confirmed UX & Visual Decisions (approved by user):**
  1. **Primary Navigation (5 tabs):** `Top`, `Search`, `Artists`, `Latest`, `My Songs` in the bottom `NavigationBar` (mobile) / `NavigationRail` (tablet/desktop), with secondary destinations (`Playlists`, `Favourites`, `History`, `SongCast`, `Chord Diagrams`, `Feedback`, `Settings`, `Admin`) in the `NavigationDrawer`.
  2. **Catalog & Language Filters:** Hide the language filter strip behind a top-bar **Language filter** icon button (with active badge/sheet) on `Top` and `Artists` to save vertical space; show subtle inline metadata badges (key, tempo, capo, `TAB`) on song list rows.
  3. **Song Preview Top Bar:** Clean top bar with 3-4 customizable quick-action icons (Transpose, Autoscroll, Chords, Quick Settings) + overflow menu for remaining actions.
  4. **Quick Action Panels:** Docked non-blocking bottom bar for **Transpose** and **Autoscroll** (keeping lyrics scrollable above it); modal bottom sheets for **Quick Settings** and **Chord Diagrams**.
  5. **Vector Chord Diagrams:** Vertical fretboard default (nut at top) with toggle to Horizontal; opened via a dedicated sheet listing all unique chords in the song, plus tapping any chord directly in the lyrics.
  6. **Strumming Pattern Player:** Compact collapsible pill/bar under the Song Preview top bar (only shown when a song defines a strumming pattern) with a Play/Stop toggle driving a visual beat bar + synthesized click/strum audio.
  7. **Theme & Colors:** Dark-first Material 3 (deep slate/indigo surface, crisp white lyrics, warm coral/red chords) + Light mode + optional **Pure Black (AMOLED)** dark-theme toggle in Settings.
  8. **My Songs Folders (Phase 6):** File-manager style, showing folders as rows at the top of `My Songs` that drill down into each folder view, with unfiled songs listed below and folder CRUD actions.
  9. **Song Editor & Chord Tools (Phase 6):** Single-page editor with a collapsible Metadata card, monospace lyrics area, and Live Preview toggle (auto side-by-side Edit | Preview on wide desktop screens); compact quick action bar (`[ ]`, Undo/Redo, Detect/Fix, Insert Tab) + a **Tools** bottom sheet with all 11 chord tools; **AI Helper** sheet supporting both zero-config Smart Prompt Builder and optional BYOK Gemini API formatter; compact **CrossTrack** status bar at the top of `My Songs` opening the CrossTrack session sheet.
  10. **Sharing & SongCast v2 (Phase 7):** Clean SongCast hub with two prominent cards ("Start a Cast room" / "Join by 6-digit code") + active room dashboard and attached playlist queue; docked non-blocking SongCast bottom bar inside Song Preview with Presenter Prev/Next/scroll-mode or Spectator follow toggles + shared Queue sheet; full-screen shared song/playlist preview with expiry banner and Save action; no separate share-management UI (create & copy links directly); include backend `B1` (`/c/{short_id}` room link redirect) alongside Phase 7.
  11. **Account, Feedback, Backups, Settings & Admin (Phase 8):** 6 drill-down Settings categories with top search filter; 2-tab Feedback & Proposals screen ("Inbox" with unread badge & "My Proposals" with line diff vs original) plus "Propose to catalog" on custom songs; Portable JSON + legacy `.bak` import + 1-tap `drive.file` PKCE Google Drive sync via build-time `GOOGLE_DRIVE_CLIENT_ID` (hidden cleanly when unset); hide "Admin" from main drawer until signed in via token/secret command, revealing 3 tabs (Proposals with diff, Catalog, Feedback); include backend `B2` daily Slack digest command alongside Phase 8.
  12. **Platform Integrations, PWA & Android TV (Phase 9):** Full zero-plugin Kotlin `MethodChannel` in `MainActivity.kt` (Wake lock, Volume Up/Down interception, Headset/Media buttons, App Links/Deep Links, SAF folder auto-backup & native file picker) paired with Web file download/upload & Screen Wake Lock API; full Desktop/Web/TV keyboard & D-pad shortcut suite (`Space`, `↑`/`↓`, `+`/`-`, `/`, `R`, `F`, `Esc`, and TV focus highlights); Android TV `LEANBACK_LAUNCHER` + vector banner; `/app/` static PWA serving and optional `/ui/*` -> `/app/` redirects in `songbook-api`.
  13. **Interactive UX sign-off:** Ask the user via structured options before introducing major UI/UX changes in upcoming phases.

---

## 3. Verification & Agent-Friendly Developer Workflow

Every phase is structured so an AI agent (or human) can verify changes **locally in seconds without an Android emulator**:
- **`AGENTS.md` at repo root** (and `flutter/AGENTS.md`): Architecture map, API v2 contract pointers, `Makefile` commands, test & screenshot workflow, coding conventions.
- **Root `Makefile` targets** (delegating cleanly to `flutter/`):
  - `make fl-analyze` — `dart analyze --fatal-infos`
  - `make fl-test` — pure Dart + Flutter widget/golden unit tests (`flutter test`)
  - `make fl-test-golden` — update/verify golden UI PNGs (`flutter test --update-goldens`)
  - `make fl-web-run` / `make fl-web-build` (`--base-href=/app/`) / `make fl-web-serve` — instant Web dev & release server
  - `make fl-web-screenshots` — headless Playwright/Chromium script capturing mobile (`390×844`) + desktop (`1280×800`) PNG screenshots of key routes into `flutter/build/screenshots/`
  - `make fl-linux-run` — Linux desktop phone-sized (`450×800`) runner with arrow-key D-pad emulation
  - `make fl-apk-debug` / `make fl-apk-release` — Android APK builds (`dev.igrek.songbook`)
  - `make fl-seed-catalog` — fetch live `/api/v2/catalog/songs` snapshot and write compressed offline seed asset (`flutter/assets/seed/catalog.json.gz`)

---

## 4. Phased Implementation Plan (Small, Verifiable Deliverables)

Each task has an explicit **Deliverable** and **Verification** step.

---

### Phase 0 — Foundation, Tooling & Agent Ergonomics [DONE]
*Goal: Bootable minimal Flutter app on Web, Linux, and Android (`dev.igrek.songbook`), CI-ready, with screenshot & test harness.*

- **0.1 Scaffold `flutter/` project & package config**
  - Create Flutter project (`dev.igrek.songbook`), enable Web, Android (Kotlin, SDK 36, `minSdk 21`), Linux.
  - Configure `pubspec.yaml`, strict `analysis_options.yaml`, bundled FOSS fonts (`Roboto`, `Noto Serif`, `Roboto Mono`), PWA `web/manifest.json` (`start_url: "/app/"`, `scope: "/app/"`) + icons + iOS Safari PWA meta tags.
  - *Verify:* `flutter analyze`, `flutter build web --base-href=/app/`, `flutter build linux`, `flutter build apk --debug` all succeed.
- **0.2 `Makefile`, `AGENTS.md` & CI workflow**
  - Add `AGENTS.md` documenting dual Android/Flutter layout, API v2 rules, storage, and test commands.
  - Add `fl-*` targets to `Makefile` + GitHub Actions workflow `.github/workflows/flutter-test.yml` running `flutter analyze`, `flutter test`, and `flutter build web`.
  - *Verify:* `make fl-analyze && make fl-test && make fl-web-build` passes cleanly.
- **0.3 Linux dev window & Screenshot verification toolkit**
  - Wire `window_manager` on Linux to default `450×800` (phone 9:16 portrait) with keyboard shortcut to toggle tablet/desktop width.
  - Add Flutter golden test helper (`test/golden/`) + lightweight Playwright web screenshot script (`scripts/web_screenshots.py`) outputting mobile & desktop PNGs.
  - *Verify:* Running `make fl-web-screenshots` produces valid PNG screenshots of the shell app.
- **0.4 App Shell, Material 3 Theme & `go_router` Skeleton**
  - Implement Dark/Light M3 themes + `StatefulShellRoute.indexedStack` with 4 bottom tabs (`Top`, `Search`, `Artists`, `Latest`) + navigation drawer (responsive rail/drawer on tablet & desktop) preserving scroll state across tabs.
  - *Verify:* Widget test + Web/Linux visual check navigating all tabs and drawer routes with mouse, touch, and keyboard.

---

### Phase 1 — Data Layer, Persistence & v1 → v2 Data Migration *(Design First!)* [DONE]
*Goal: Zero-data-loss storage & migration verified against real Android v1 files before building feature UIs.*

- **1.1 Core Domain Models & Storage Interfaces**
  - Define immutable models: `Song`, `SongVersion`, `Artist`, `CustomSong` (with `folder`, local `versionHistory` snapshots, `metadata`), `Playlist`, `HistoryEntry`, `SongTweak` (transposition, autoscroll speed), `AppSettings`, `CatalogSyncState`.
  - Define `CatalogStore` and `UserDataStore` abstract interfaces.
  - *Verify:* Unit tests for JSON serialization round-trips and unknown `metadata` key preservation.
- **1.2 Cross-Platform Persistence (`drift` / IndexedDB) + Debounced Safe Writes**
  - Implement `CatalogStore` & `UserDataStore` with transactional Drift SQLite (Android/Linux) and Web storage (Drift WASM or `idb_shim`).
  - Add debounced writer (e.g., 500ms–1s debounce with flush on app pause/lifecycle) + atomic transaction/backup-slot safety so OS kills never corrupt state.
  - *Verify:* Unit tests for CRUD, concurrent debounced saves, crash/recovery behavior, and Web/native parity.
- **1.3 Secure Device Account Identity (`X-Songbook-Device-Id`)**
  - Implement `SecureKvStore` (`flutter_secure_storage` native, WebCrypto/`localStorage` web).
  - Auto-generate 32-hex UUID on first launch if no migrated `device.1.json:uid` exists; never log or put in URLs.
  - On Web/iOS PWA, track storage persistence (`navigator.storage.persist()`) and surface a clear backup/sync reminder banner if unbacked-up custom data exists.
  - *Verify:* Unit tests ensuring ID stability across restarts and redaction in logs.
- **1.4 Android v1 → Flutter v2 Migrator & Legacy `.bak` Decoder**
  - Implement `LegacyV1Migrator` reading:
    1. All v1 internal JSON files (`customsongs.1.json`, `favourites.1.json`, `playlist.1.json`, `history.1.json`, `transpose.1.json`, `preferences.1.json`, `exclusion.2.json`, `songtweak.1.json`, `device.1.json`; gracefully ignoring `unlocked.1.json`).
    2. Legacy `.bak` (`CompositeBackup` Base64 → AES-128-CBC → GZIP → JSON) and `customsongs.json` exports.
    3. Deferred public song ID remapper: stores legacy numeric public IDs and resolves them to API v2 UUIDs via `legacy_id` as soon as the v2 catalog is available (preserving unresolved entries as "unavailable" rather than deleting them!).
  - **Fixture strategy (two-stage):** First, build realistic synthetic v1 JSON & encrypted `.bak` test fixtures derived directly from the Android v1 DAO/serializer code (covering custom songs with Polish diacritics/notations, mixed public+custom playlists, favourites, history, transpositions, preferences, language exclusions, song tweaks, device UID, and edge cases like 0-byte fallback & missing public IDs). Then, once the v2 app is ready (Phase 10.1), re-verify against the real production v1 `.bak` + `device.1.json` files provided by the user.
  - *Verify:* Automated test suite verifying 100% lossless migration of all synthetic v1 fixtures (and later real production fixtures in Phase 10.1).

---

### Phase 2 — API v2 Client & Offline-First Catalog Sync [DONE]
*Goal: Full API v2 HTTP client, offline catalog seed, and incremental revision-cursor sync.*

- **2.1 API v2 `Dio` Client & Error Handling**
  - Base URL `https://songbook.igrek.dev/api/v2` (configurable for dev/staging).
  - Interceptors injecting `X-Songbook-Device-Id`, optional `X-Auth-Token` (admin routes only), structured API error parsing (`validation_error`, `not_found`, `resync_required`, `rate_limited` 429 with backoff/UI toast).
  - *Verify:* Unit tests with mocked `Dio` adapter covering auth headers, 410, 429, and network offline errors.
- **2.2 Offline First-Launch Catalog Seed**
  - Add `scripts/generate_seed.py` (`make fl-seed-catalog`) pulling `/api/v2/catalog/songs` + manifest into a gzipped JSON asset (`assets/seed/catalog.json.gz`, ~1–2 MB for ~840 songs) bundled with the app.
  - On first launch, hydrate `CatalogStore` from the bundled seed immediately (instant offline usability!), recording its `revision` and `catalog_version`.
  - *Verify:* Cold-start test with network disabled opens full catalog in <1s.
- **2.3 Incremental Catalog Sync Engine**
  - Implement exact `API_V2.md` §4 algorithm:
    1. `GET /catalog/manifest` → skip if local `revision` matches.
    2. If unseeded: paginated `GET /catalog/songs?limit=200` (store page-1 `revision`), then drain `GET /catalog/changes?since_revision=<snapshot_revision>`.
    3. Otherwise: paginate `GET /catalog/changes?since_revision=<last_revision>&limit=500`, applying `song.upsert`, `song.delete`, `artist.upsert`, `artist.delete`, `catalog.version` in revision order.
    4. On `410 resync_required`: wipe local public catalog (never touching custom songs, playlists, favourites, history) and run full snapshot.
  - Trigger legacy public ID → UUID remapping after first catalog hydration.
  - *Verify:* Contract tests replaying create/update/artist-rename/delete/410 sequences and asserting final local DB equals a fresh snapshot.

---

### Phase 3 — Pure Dart Chord Engine & Tab Support [DONE]
*Goal: 100% pure-Dart port of the chord engine, validated against all existing Android unit test cases + new guitar tab sections.*

- **3.1 Chord Syntax, 6 Notations & Parser**
  - Port `ChordsNotation` (English, German, German-is, Dutch, Japanese, Solfege), `ChordSyntax` (90+ suffixes, `falseFriends`), `LyricsExtractor`, and `ChordParser` (single + slash compound chords, `originalModifier` preservation).
  - *Verify:* Port all test cases from Android's `ChordsParserTest`, `LyricsExtractorTest`, `ChordsNotationConverterTest`.
- **3.2 Transposer, Key Detector & Notation Converter**
  - Port `ChordsTransposer`, `KeyDetector` (12 major/minor scales, diatonic triad scoring, sharpness tie-breaker), `UniqueChordsFinder`, and `ChordsRenderer`.
  - *Verify:* Port Android's `ChordsTransposerTest`, `KeyDetectorTest`, `UniqueChordsFinderTest`, `ChordFormatTest`.
- **3.3 Lyrics Arranger & Line Wrapper (with Flutter `TextPainter` metrics)**
  - Abstract `TextWidthMeasurer` (mockable in unit tests; backed by `TextPainter` in Flutter).
  - Port all 5 display styles: `ChordsAbove` (overlap prevention, lone end-of-line alignment, synchronized `DoubleLineWrapper` with `↵`), `ChordsInline`, `ChordsAlignedRight`, `ChordsOnly`, `LyricsOnly`, plus horizontal-scroll unwrapped mode.
  - *Verify:* Port Android's `LyricsArrangerTest`, `LineWrapperTest`, `DoubleLineWrapperTest`, `LyricsTransformTest`.
- **3.4 Mixed Chords/Lyrics + Guitar Tabs Sections**
  - Extend `LyricsExtractor` & arranger with tab block markup: `{section:tab}` … `{/section}` (and ChordPro-compatible aliases `{start_of_tab}`/`{sot}` … `{end_of_tab}`/`{eot}`), plus rendering `SongVersion.metadata.tabs` if provided separately.
  - Tab blocks render in monospace, never soft-wrap (preserving vertical string alignment), and allow horizontal scrolling inside/across the block on narrow screens.
  - *Verify:* Unit tests for mixed lyrics+chords+tab parsing, transposition (ignoring tab fret lines while transposing chord blocks), and golden visual test on phone width (`390px`).

---

### Phase 4 — Catalog Discovery, Library & Playlists UI [DONE]
*Goal: Complete song browsing experience with modern M3 bottom tabs, arbitrary language filtering, and multi-version support.*

- **4.1 Bottom-Tab Discovery Screens (`Top`, `Search`, `Artists`, `Latest`)**
  - **Top:** Ranked catalog + custom songs, sort/filter bar.
  - **Search:** Instant debounced search with Polish/diacritic folding (`StringSimplifier`), relevance scoring (title prefix > title contains > artist > lyrics full-text), plus structured filters from API v2 metadata (`language`, `key`, `has_tabs`, `has_strumming`, `tag`).
  - **Artists:** Alphabetical M2M artist tree (songs with multiple artists appear under each; artistless songs under "Others"), scroll position memory when navigating back.
  - **Latest:** Recently updated catalog songs + pull-to-refresh incremental sync + catalog version indicator.
  - **Dynamic Languages:** Populate language filter dynamically from synced catalog languages (not hardcoded PL/EN), supporting arbitrary ISO language codes.
  - *Verify:* Widget tests for search relevance/diacritics, multi-artist grouping, dynamic language filtering, and Web screenshots.
- **4.2 Library Screens (`Favourites`, `History`, `Playlists`, `Random Song`)**
  - Favourites list, Open History (last 50), Random Song opener (respecting favourite/playlist/language filters, swipe-to-rerandomize).
  - Playlists: CRUD, drag-and-drop reordering (`ReorderableListView`), `PlaylistFill` multi-select search screen, graceful display of unavailable/deleted public songs, share playlist button (wired in Phase 7).
  - Song context menu (long-press / 3-dots): Open, Add to playlist, Toggle favourite, Copy to My Songs, Share, Song Details (showing structured metadata: key, tempo, metre, strumming, capo, external YouTube link), Admin edit (when admin active).
  - *Verify:* Widget tests for playlist reorder & persistence, unavailable song resilience, and screenshots.

---

### Phase 5 — Song Preview, Autoscroll, Vector Chord Diagrams & Strumming [DONE]
*Goal: Best-in-class playing experience on touch, desktop mouse/keyboard, and tablets.*

- **5.1 Song Preview Canvas (`CustomPainter`) & Gestures**
  - Render arranged lyrics/chords/comments/tabs using `CustomPainter` + `TextPainter` with Dark/Light themes, pinch-to-zoom font scaling (`5..minScreen/5`), smooth vertical/horizontal scrolling, fullscreen toggle + floating exit button, horizontal swipe for prev/next in playlist or re-randomizing.
  - **Multi-version switcher:** Chip/dropdown in preview bar when a song has >1 `SongVersion` (shows version number, key, language, tabs/strumming badges).
  - **Customizable top bar:** Settings toggle choosing which shortcut actions appear directly in the preview app bar (e.g. Random Song, Chord Diagrams, Transpose, Autoscroll, Cast, Quick Settings) vs overflow menu.
  - *Verify:* Golden tests across all 5 display styles, dark/bright themes, tab sections, and multi-version switching.
- **5.2 Quick Action Panels (with Proper Titles) & Quick Settings Modal**
  - Titled overlay/bottom panels: **Transpose** (`-5`, `-1`, `0`, `+1`, `+5`, detected key display), **Autoscroll** (play/pause, speed slider, per-song speed toggle), **SongCast** (live status/controls), and **Quick Settings** modal (instant switch of Display Style, Show/Hide Lyrics, Instrument, Font Size, Color Scheme without leaving the song).
  - *Verify:* Widget tests verifying live re-render when changing style/instrument/transposition inside preview.
- **5.3 5-State Eye-Focus Autoscroll Engine**
  - Port `AutoscrollService` (`OFF`, `WAITING`, `SCROLLING`, `ENDING`, `NEXT_SONG_COUNTDOWN`), 60ms ticker, blue eye-focus zone overlay, manual scroll speed auto-adjustment, per-song speed memory, double-tap start / single-tap stop, and playlist auto-advance.
  - *Verify:* Fake-async unit tests covering all 5 state transitions, manual speed nudge, and auto-advance.
- **5.4 Vector Chord Diagrams, Diagram Browser & Fretboard Chord Detector**
  - Port Guitar (~3000 voicings), Ukulele, and Mandolin voicing maps + enharmonic expansion + procedural Piano keyboard generator.
  - Replace ASCII art with crisp vector `CustomPainter` fretboard diagrams (supporting both Vertical and Horizontal layouts, barre arcs, muted `×` / open `○`, base fret indicator, swipe/cycle alternate voicings).
  - **Chord Diagram Browser screen:** Pick root note (`C`..`B` in user's notation) → browse/filter all variants (`Cmaj7`, `Cadd9`, etc.) across all 4 instruments.
  - **Interactive Chord Detector:** Tap fret positions on a virtual guitar/ukulele fretboard → match against voicing database + pitch-class interval analyzer to identify chord name(s).
  - *Verify:* Port Android's `AllDiagramBuildTest` / `DuplicatesTest`, unit tests for reverse chord detection, and golden PNGs of guitar/ukulele/mandolin/piano diagrams.
- **5.5 Strumming Pattern Editor & Audio/Visual Playback**
  - Structured strumming pattern display (e.g. `D - DU - UDU` with tempo BPM & metre `4/4`) shown as an optional compact badge/bar on Song Preview with a small **Play/Stop** button.
  - Plays looping visual beat indicator + lightweight acoustic strum/click audio cue at `tempo_bpm`.
  - *Verify:* Unit tests for pattern parser (`D`, `U`, `X`, `-`, accents) and timing calculator; manual Web/Linux audio check.

---

### Phase 6 — Custom Songs, Folders, Chord Editor, History & AI Helper [DONE]
*Goal: Full-featured custom song management, chord editing tools, local version history, and guided format compliance.*

- **6.1 Custom Songs List with Folders & Local Version History**
  - Organize custom songs into user-created folders (filter by folder, move song to folder, 5 sort modes + folder grouping).
  - Automatic local version snapshots: keep last N (e.g. 10) previous versions per custom song on save, with a "Version History" viewer allowing diff inspection and one-tap restore.
  - Import/export single song `.txt`/`.cho`/`.chordpro` (reading/writing extended metadata headers: `{title}`, `{artist}`, `{chords_notation}`, `{key}`, `{tempo_bpm}`, `{metre}`, `{strumming_pattern}`, `{language}`) and bulk `customsongs.json`. (Optional lightweight PDF text import on native/web.)
  - *Verify:* Unit tests for folder CRUD, rolling version history cap/restore, and extended `.txt` header round-trip.
- **6.2 Song Editor, All 11 Chord Tools & Validation**
  - Clean editor UI (monospace lyrics, undo/redo stack, structured metadata collapsible section for key, tempo, metre, strumming pattern, language, author, comment, insert `{section:tab}` template).
  - Port all 11 `ChordsEditorTransformer` tools (detect chords, chords-above-to-inline, chords-above-to-right, align misplaced mid-word chords, convert notation, remove double blank lines, strip brackets, unmark chords, `-is` to `#`, permanent transpose, reformat & trim) + live inline validation (`quietValidate`).
  - *Verify:* Port all 8 Android `editor/*Test.kt` suites (`AlignMisplacedChordsTest`, `ChordsMarkingTest`, `DetectChordsMoveInlineTest`, `LyricsReformatTest`, `MoveChordsFromAboveInlineTest`, `MoveChordsFromAboveRightTest`, `RemoveBracketsTest`, `SelectNextLineTest`).
- **6.3 Interactive Editor Tutorial ("Every Breath You Take")**
  - Built-in illustrated guide & interactive example demonstrating *Every Breath You Take* (bad "chords-above" vs good inline `[chord]` placement, syllable splitting, why wrapping breaks non-inline chords, and why non-standard proposals get rejected).
  - Linked directly from Editor help button, first-time Editor tip, and Proposal submission screen (with pre-submit validation checklist).
  - *Verify:* Widget test & visual screenshot review.
- **6.4 AI / Gemini Chord Assistant**
  - Two clean, zero-bloat modes:
    1. **Smart Prompt Builder (Zero Config / Always Free):** Given title + artist (+ optional raw pasted lyrics/UG chords), copies a tailored prompt with Songbook's exact inline chord rules for pasting into Gemini/ChatGPT/Claude, with a one-click "Paste & Validate Result" button.
    2. **Optional Direct Gemini API (BYOK Free Tier):** User optionally enters their own free Google AI Studio API key (stored in `SecureKvStore`, never sent to Songbook servers) to auto-format/align chords or generate inline chords directly in the editor, followed by automatic `quietValidate` check.
  - *Verify:* Unit tests for prompt generation and response sanitization/validation.
- **6.5 Cross-Platform Custom Song Sync ("CrossTrack")**
  - Rename old "Sync Editor" to **CrossTrack**.
  - Implement automatic background LWW CRDT sync for quick temporary (24h) cross-device editing using `/api/v2/editor` (respecting tombstones, hashes, and `update_timestamp`), plus clear indicator of sync status.
  - Long-term multi-device persistence & settings backup stay server-free via Drive/local backups (Phase 8.4).
  - On the Flutter Web PWA at `songbook.igrek.dev/app/`, the exact same full-featured Song Editor (with all 11 chord tools!) replaces the need for a separate bespoke web editor UI.
  - *Verify:* Unit tests for LWW conflict resolution, tombstone deletion propagation, and offline queue reconciliation.

---

### Phase 7 — Sharing, SongCast v2 & Deep Links [DONE]
*Goal: Reliable raw-WebSocket SongCast with shared playlist queue, unified `/s/{short_id}` links, and room deep links.*

- **7.1 Unified Sharing (`/api/v2/shares`) & Legacy Compatibility**
  - Share custom/official song → `POST /api/v2/shares/songs` → `https://songbook.igrek.dev/s/{short_id}` (30-day TTL, revocable by owner).
  - Share playlist (uploading referenced custom songs once via `/shares/songs`, then `POST /shares/playlists`) → single short link.
  - Incoming `/s/{short_id}` resolver (`GET /api/v2/shares/{short_id}`): preview song or playlist, save song/playlist locally, handle expired/unavailable items gracefully.
  - Manage & revoke own shares (`GET /accounts/me/shares`, `DELETE /shares/{short_id}`).
  - Read-only decoder for legacy `/song?d=<gzip-protobuf>` links so old bookmarks still open.
  - *Verify:* Unit tests for share resolution, unavailable entries, and legacy protobuf decoding.
- **7.2 SongCast v2 over Raw WebSocket + Reliability Fixes**
  - Connect to `wss://songbook.igrek.dev/api/v2/cast/{short_id}/events/ws` via `web_socket_channel`.
  - **Reliability design (fixing v1 lag & dropped songs):**
    - Automatic exponential-backoff reconnect + heartbeat watchdog (expecting server 10s `ping`).
    - Authoritative state reconciliation (`GET /api/v2/cast/{short_id}`) on connect, reconnect, app resume, and every event (deduplicated by `updated_at`/song ID).
    - Optimistic presenter updates + throttled scroll sync (`SHARE_SCROLL` & `SLIDES_1/2/4/8` with animated spectator slides).
    - Spectator toggles (auto-open song, follow scroll, follow transposition, **full display-style & instrument customization on Web & Mobile**!).
  - *Verify:* Unit tests with fake WebSocket stream simulating disconnects, missed events, reconnect resync, and slide transitions.
- **7.3 SongCast Shared Playlist Queue & Room Deep Links**
  - Presenter attaches a local playlist to Cast (`POST /shares/playlists` → `POST /cast/{short_id}/playlist`), controls active track (`select`/`next`/`previous`), and shares playlist name + current song.
  - Spectators see the live cast playlist queue (including custom songs), see which song is playing, and can save any song or the whole playlist locally with one tap.
  - Room share link (`https://songbook.igrek.dev/c/{short_id}` or legacy `/ui/cast/{short_id}/spectate` redirecting to `/app/cast/{short_id}`): opens app/PWA directly into the room without retyping the 6-digit code.
  - *Verify:* Two-tab Web browser test (Presenter tab + Spectator tab) verifying playlist queue sync, scroll/slide sync, transposition sync, and direct room-link join.

---

### Phase 8 — Account, Proposals (Incubator), Feedback Inbox, Backups & Admin [DONE]
*Goal: Complete user lifecycle, transparent user-accessible backups, two-way feedback, and clean admin tools.*

- **8.1 Account Profile & Nickname**
  - Sync device account (`POST /api/v2/accounts`, `GET /accounts/me`), default random `Adjective Animal` display name, allow editing via `PATCH /accounts/me`, and GDPR-clean "Delete my server data" (`DELETE /accounts/me`).
  - *Verify:* Unit + API integration tests.
- **8.2 Two-Way Feedback Inbox**
  - Replace old one-way Contact & Missing Song forms with `POST /api/v2/feedback/threads`.
  - Add **Inbox** screen (`GET /feedback/threads`) with unread badge (polled on startup & via `/accounts/me`), full chat-style thread view with admin replies, reply box, mark-read, and permanent delete (`DELETE /feedback/threads/{id}`), noting 90-day auto-purge.
  - *Verify:* Widget + mocked API tests for unread badge, reply flow, and thread deletion.
- **8.3 Song Proposals & Incubator**
  - Submit custom song or improvement to an official song (`POST /api/v2/proposals` with `original_song_id`), auto-detect language, enforce chord validation & show format reminder.
  - **My Proposals** list (`GET /accounts/me/proposals`) showing status (`proposed`/`approved`/`rejected`) and a **line-by-line visual diff** vs the original official song when `original_song_id` is set.
  - *(Post-MVP milestone additions [B3–B4]: Public Incubator list of other users' proposals, admin remarks/comments on proposals, Top Uploaders leaderboard.)*
  - *Verify:* Unit tests for diff computation and submission validation.
- **8.4 User-Accessible Backups, Multi-Device Drive Sync & Live Drive Song Edit**
  - **Local Portable Backup (all platforms, zero Play Services):** Export/import human-readable `songbook-backup-YYYY-MM-DD.json` (custom songs, playlists, favourites, history, transpositions, preferences, exclusions, per-song speeds) + legacy `.bak` import.
  - **Automatic Local Folder Backup (Android SAF / Linux):** Using an Android SAF folder helper, user picks a visible folder once (e.g., `Documents/Songbook` or a Syncthing/Drive-synced folder!) and Songbook quietly writes debounced rolling backups there — zero backend load, 100% F-Droid compatible, completely user-owned!
  - **Optional Google Drive (Pure OAuth2 PKCE + REST, no Play Services):**
    - Store backups & multi-device personal sync state (custom songs + settings + playlists/favourites) in a **visible `Songbook/` folder** on Google Drive (not hidden `appDataFolder`) using `drive.file` scope (least privilege: app only accesses files it created or user explicitly opened; Songbook server never stores user backups or touches OAuth tokens!).
    - **Live Drive Song Editor:** Open a `.txt` song from Google Drive, edit in Songbook, save in-place back to Drive.
    - For **sharing with other users**, keep Songbook API v2's 30-day `/api/v2/shares` rather than sharing Google Drive access with the backend.
  - *Verify:* Unit tests for backup JSON export/import round-trip and LWW merge on Drive sync; manual test of SAF folder backup + Drive OAuth loopback on Linux & Android.
- **8.5 Hierarchical Settings Redesign**
  - Replace the flat 35-item list with clean Material 3 grouped categories (Searchable / drill-down sub-pages):
    1. *Display & Reading* (theme, font family, font size, display style, horizontal scroll, keep screen on, customizable preview top bar)
    2. *Chords & Instruments* (notation, force sharps, instrument, diagram orientation, restore transposition)
    3. *Autoscroll & Controls* (speed, auto-adjust, individual speed, autostart, auto-next, eye-focus indicator, volume keys, headset/media button behavior)
    4. *Catalog & Languages* (song languages filter, sync now, catalog info)
    5. *Backup, Sync & Account* (nickname, CrossTrack sync, local/SAF auto-backup, Drive backup, import v1 `.bak`, delete server account)
    6. *About & Help* (editor tutorial, chord format guide, changelog, app/catalog version, subtle secret-command trigger)
  - *Verify:* Widget tests & mobile/desktop screenshots.
- **8.6 Modern Admin Panel & Safe Secret Commands**
  - Token login (`X-Auth-Token` stored in `SecureKvStore`, verified via `GET /api/v2/admin/me` displaying active scopes & expiry).
  - Dedicated tabbed **Admin Panel**:
    - **Proposals queue:** List, inspect **colored diff** against `original_song`, edit overrides, Approve / Reject / Delete.
    - **Catalog management:** Create/edit/delete official songs & multi-versions, edit `rank` (and future modifier), create/rename artists.
    - **Feedback moderation:** View open threads, reply directly from the app, close threads.
  - **Secret Commands (`CommanderService`):** Keep safe/useful commands (`logs`, `login <token>`, `udid get/set`, `reset config|songs|user`, `moo`/`dupa`/`okon` cow easter egg). Drop unsafe/obsolete ones (`shell`, `unlock`, `hush`, `ad show`, `goto shop`, `goto bt-share`, `firebase *`).
  - *Verify:* Widget + mocked API tests for proposal diff approval, feedback reply, and secret command parsing.

---

### Phase 9 — Platform Polish: Android Native Hooks, PWA & Android TV [DONE]
*Goal: Native Android hardware controls, production PWA polish, and TV D-pad ergonomics.*

- **9.1 Android Native Kotlin Hooks (`flutter/android/`)**
  - Thin Kotlin `MethodChannel` in `MainActivity.kt` for:
    - Hardware **Volume Up/Down** interception on Song Preview (adjust autoscroll speed / start / stop).
    - **Headset / Media Button** (`MediaSession` / `KEYCODE_HEADSETHOOK`, `MEDIA_PLAY_PAUSE`, `MEDIA_NEXT`/`PREVIOUS`) mapped to `MediaButtonBehaviour`.
  - Configure `AndroidManifest.xml` App Links for `https://songbook.igrek.dev/s/*`, `https://songbook.igrek.dev/c/*`, `songbook://songbook.igrek.dev/*`, and legacy `/song?d=*`.
  - Keep screen on (`wakelock_plus`) while previewing songs.
  - *Verify:* Manual check on physical Android device (side-by-side with `igrek.songbook`!).
- **9.2 Web PWA Deployment at `/app/` & Desktop Polish**
  - Configure PWA offline caching (service worker), install prompt, iOS Safari `apple-mobile-web-app-capable`, responsive tablet/desktop layouts (side navigation rail, keyboard shortcuts: arrows, spacebar for autoscroll, `+/-` transpose, `/` search).
  - Deploy the Flutter Web PWA at **`https://songbook.igrek.dev/app/`** (`--base-href=/app/`), and point applicable legacy `/ui/*` links (e.g., `/ui/cast/{id}/spectate`, `/ui/editor/session/{id}`) to `/app/...` while keeping the old routes available during evaluation before any full legacy UI removal.
  - *Verify:* Lighthouse PWA audit + desktop/mobile Playwright screenshot sweep against `/app/`.
- **9.3 Android TV & D-Pad Navigation (Final Platform Phase)**
  - Wire unified `Shortcuts` + `Actions` + `FocusTraversalGroup` across catalog lists, tabs, and preview — tested continuously during development via **Linux desktop arrow keys**!
  - Add Android TV `LEANBACK_LAUNCHER` intent filter, `android:banner`, `uses-feature leanback/touchscreen required="false"`, and TV-friendly focus highlights.
  - *Verify:* Full keyboard-only navigation pass on Linux + Android TV emulator/device smoke test.

---

### Phase 10 — Release Cutover, F-Droid & Decommissioning [IN PROGRESS]
*Goal: Safe production cutover with zero user data loss.*

- **10.1 Pre-Release Verification & Real Migration Rehearsal**
  - Run automated tests and golden checks, then execute full migration test suite against the **real production Android v1 `songbook-backup-*.bak` + `device.1.json`** files provided by the user, plus side-by-side manual verification on an Android device.
- **10.2 Package Switch & Store Configuration**
  - Switch `applicationId` from `dev.igrek.songbook` to `igrek.songbook` (matching signing key for seamless Play Store update).
  - Update Google Play Console declarations: **No ads**, **No in-app purchases**, updated Data Safety form (no Crashlytics/Analytics).
  - Add Fastlane metadata and submit F-Droid recipe (`fdroiddata`).
- **10.3 Legacy Backend Decommissioning**
  - Once v2 adoption stabilizes, shut down `chords.igrek.dev`, `antechamber.igrek.dev`, `feedback.igrek.dev`, remove legacy aliases & old `/ui/*` templates from `songbook-api`, and purge legacy user data dumps per `MIGRATION_PLAN.md` §7.

---

## 5. Backend Extensions (`songbook-api`)

The live `songbook-api` v2.2.0 covers core catalog, accounts, shares (30-day TTL kept as-is), cast, proposals, feedback, editor, and admin out of the box. Permanent personal backups/sync stay client-side (Drive/local), so no new persistent server sync tables are needed.

### 5.1 In-Scope v2 MVP Backend Additions (Done)
| # | Feature | Backend Change | Status |
|---|---|---|---|
| B0 | **PWA Static Mount & `/ui/*` Pointers** | Serve Flutter Web build at `https://songbook.igrek.dev/app/` (with SPA fallback for `/app/*`), `/.well-known/assetlinks.json`, and redirect/link applicable `/ui/*` routes to `/app/...` while keeping legacy UI intact. | Done |
| B1 | **Cast Room Deep Link** | Added `GET /c/{short_id}` redirect to `/app/#/cast/{short_id}`, updated `/.well-known/assetlinks.json`, and fixed `CastStreamer` cross-thread WebSocket queue delivery. | Done |
| B2 | **Feedback Slack Evening Digest** | Added `send_slack_digest` management command with optional `SLACK_WEBHOOK_URL` listing unread feedback threads with direct admin links. | Done (needs prod env/cron) |
| B6 | **Stateless Google Drive OAuth Proxy** | Added `GET /api/v2/drive/oauth/config`, `POST /api/v2/drive/oauth/exchange`, and `POST /api/v2/drive/oauth/refresh` holding `GOOGLE_DRIVE_CLIENT_ID` / `GOOGLE_DRIVE_CLIENT_SECRET` in env with zero DB storage so Web PWA, Android, and Linux obtain durable refresh tokens. | Done (needs Google OAuth Client + prod env) |

### 5.2 Post-MVP Backend Milestone (after core v2 parity ships)
| # | Feature | Proposed Backend Change |
|---|---|---|
| B3 | **Incubator Remarks & Public Incubator** | Add `GET /api/v2/proposals/public` (sanitized list of pending proposals), `ProposalRemark` model (`POST/GET /proposals/{id}/remarks` + admin reply), and `rejection_reason`. |
| B4 | **Top Uploaders Leaderboard** | Add `GET /api/v2/catalog/contributors` aggregating approved proposals count per `Account.display_name` (opt-in / non-null nickname). |
| B5 | **Community Top Songs Voting** | Add `POST /api/v2/catalog/votes` (device submits list of favourite song UUIDs, deduplicated per account, 90-day TTL) + `Song.rank_modifier` admin field + periodic rank recomputation (`computed_rank + rank_modifier`). |
| B8 | **Songs Portal (Web SEO)** | Add SSR/meta-tag pages at `songbook.igrek.dev/songs/{id}` with OpenGraph tags + structured metadata (`album`, `year`, `youtube_url` in `Song.metadata`), linking into `/app/`. |

---

## 6. Cross-Reference: Every Requirement from Master Prompt

| Requirement | Planned Location |
|---|---|
| Flutter rewrite in `flutter/`, keep old Android code | Phase 0.1 |
| `dev.igrek.songbook` side-by-side package name | Phase 0.1 → 10.2 |
| Web primary platform + iOS PWA + Linux dev (16:9, arrow=D-pad) + Android + TV | Phase 0, 9 |
| `AGENTS.md`, `Makefile`, screenshot toolkit, no secrets | Phase 0.2, 0.3 |
| v1 → v2 data migration (files + `.bak` + legacy ID→UUID + device ID) | Phase 1.4 |
| Atomic debounced dual-safe local persistence | Phase 1.2 |
| API v2 REST catalog sync + incremental revision + offline seed + arbitrary languages | Phase 2, 4.1 |
| Multi-version songs + structured metadata + text export with metadata | Phase 2, 5.1, 6.1 |
| Drop ads, billing, Crashlytics/Firebase, Bluetooth, locks, SQLite dumps; F-Droid ready | Section 2.3, Phase 0–10 |
| Bottom tabs (Top, Search, Artists, Latest) + cached scroll state + hierarchical settings | Phase 0.4, 4.1, 8.5 |
| Panel titles, revised icons, customizable preview top bar, Quick Settings modal | Phase 5.1, 5.2 |
| Mixed chords/lyrics + guitar tabs (`{section:tab}`) | Phase 3.4, 5.1 |
| Vector chord diagrams, diagram browser, fretboard chord detector | Phase 5.4 |
| Strumming pattern editor & playback button | Phase 5.5 |
| Custom song folders + local version history + all 11 editor tools | Phase 6.1, 6.2 |
| Editor Tutorial ("Every Breath You Take") | Phase 6.3 |
| AI / Gemini chord formatting helper | Phase 6.4 |
| Rename "Sync Editor" to **CrossTrack** + hybrid CRDT sync (24h `/api/v2/editor` + Drive/local) | Phase 6.5, 8.4 |
| Unified share link (`/s/{short_id}`, 30-day TTL) + SongCast raw WS + playlist queue + room link (`/c/{short_id}`) | Phase 7, B1 |
| User-accessible backups (local/SAF + visible Drive folder) + Live Drive file edit | Phase 8.4 |
| Passwordless device UUID + random `Adjective Animal` nickname + uploader ranking | Phase 1.3, 8.1, B4 |
| Two-way Feedback inbox + Slack evening digest | Phase 8.2, B2 |
| Proposals diff + Public Incubator + remarks | Phase 8.3, B3 |
| Community Top Songs voting + admin static modifier | B5 (Post-MVP) |
| Modern Admin Panel + safe secret commands | Phase 8.6 |
| Web PWA at `songbook.igrek.dev/app/` (legacy `/ui/*` pointing to it; retire later) + Songs Portal | Phase 9.2, B0, B8 |

---

## 7. Confirmed Decisions

All architectural and scope decisions are locked:

1. **Cross-Device Sync & Backups (Unified Google Drive + Local SAF + Optional 24h Guest Sync):** Unify Custom Songs CrossTrack sync and personal backups in a single user-owned Google Drive file (`Songbook/songbook-backup-v2.json` via `drive.file` scope + `appProperties` tags for move/rename resilience) with per-song Last-Write-Wins CRDT conflict resolution, deletion tombstones, debounced automatic sync, and immediate "Sync now" across Web/Android/Linux. Use a tiny stateless OAuth exchange/refresh endpoint on `songbook.igrek.dev` (`B6`, zero server DB storage) for durable refresh tokens, local SAF folder auto-backup for offline/F-Droid users, and keep `/api/v2/editor` optionally available as "Quick 24h Guest Sync" for no-Google or borrowed-PC editing.
2. **Flutter Stack:** **`flutter_riverpod` + `go_router` + `drift`** (`drift_flutter` for SQLite on Android/Linux and WASM/IndexedDB on Web) + `dio` + `web_socket_channel`.
3. **Share Link Expiry:** Keep **30 days** (no backend change needed).
4. **Offline First-Launch Catalog Seed:** Bundle build-time gzipped JSON snapshot (`flutter/assets/seed/catalog.json.gz`, ~1.5 MB) and incrementally update via `/api/v2/catalog/changes`.
5. **Web PWA Deployment:** Deploy at **`https://songbook.igrek.dev/app/`** (`--base-href=/app/`). Point applicable legacy `/ui/*` links to it first, and evaluate before removing legacy web UIs completely.
6. **Backend Extension Schedule:** Build **B0** (`/app/` mount & `/ui/*` links), **B1** (Cast room deep link `/c/{short_id}`), and **B2** (Slack evening feedback digest) during Phases 7–9. Defer **B3–B5** (Public Incubator & remarks, Top Uploaders leaderboard, Community Voting) and **B8** (Songs Portal) to a post-MVP milestone.
7. **Sync Editor Name:** **CrossTrack**.
8. **v1 Migration Test Data:** Develop Phase 1.4 using realistic synthetic v1 JSON + encrypted `.bak` fixtures built directly from the Android v1 serialization code; run final verification against real user v1 files once the v2 app is ready (Phase 10.1).
