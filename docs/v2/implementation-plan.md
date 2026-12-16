# Songbook v2 - Implementation Plan

Chronological step-by-step Todo plan for the Songbook v2 Flutter rewrite (`flutter/`), `songbook-api` v2 integration, PWA deployment at `https://songbook.igrek.dev/app/`, Android/F-Droid release, and post-MVP roadmap.

Architecture, stack, and confirmed design decisions live in [AGENTS.md](../../AGENTS.md).

---

## 1. Foundation, Tooling & App Shell
- [x] **1.1 Scaffold `flutter/` project:** Flutter app targeting Web/PWA, Android (Kotlin, SDK 36, `minSdk 21`), Linux Desktop, and Android TV, with strict `analysis_options.yaml`, bundled FOSS fonts (`Roboto`, `RobotoMono`, `NotoSerif`), and PWA manifest (`/app/`).
- [x] **1.2 `Makefile`, `AGENTS.md` & CI:** Root `fl-*` Makefile targets, `AGENTS.md`, and GitHub Actions workflow (`.github/workflows/flutter-test.yml`).
- [x] **1.3 Linux dev window & screenshot toolkit:** `450x800` phone-ratio dev window (`Ctrl+Shift+W` toggles desktop width), golden test suite, and Playwright Web screenshot capture (`scripts/web_screenshots.py`).
- [x] **1.4 Responsive Material 3 App Shell:** Dark-first M3 theme + Light mode + AMOLED Pure Black toggle, `StatefulShellRoute.indexedStack` 5-tab navigation (`Top`, `Search`, `Artists`, `Latest`, `My Songs`) with scroll-state caching, tablet/desktop `NavigationRail`, and `NavigationDrawer` for secondary routes.

## 2. Data Layer, Persistence & v1 Migration
- [x] **2.1 Core domain models & storage interfaces:** Immutable models (`Song`, `SongVersion`, `Artist`, `CustomSong`, `Playlist`, `HistoryEntry`, `SongTweak`, `AppSettings`, `CrossTrackSyncState`) behind `CatalogStore` and `UserDataStore`.
- [x] **2.2 Cross-platform Drift persistence:** Transactional SQLite/WASM `DriftCatalogStore` and `DriftUserDataStore` with debounced safe writes and collision-free `sortOrder`.
- [x] **2.3 Device identity & Web persistence guard:** `SecureKvStore` storing `X-Songbook-Device-Id` (never logged or placed in URLs) + Web/iOS non-persistent storage backup reminder banner.
- [x] **2.4 Android v1 -> v2 migrator & `.bak` decoder:** `LegacyV1Migrator`, `LegacyBackupCodec` (AES-128-CBC + GZIP, auto-detecting `.bak` and `.bak.txt` by content), deferred legacy numeric public ID -> UUID remapping, and automatic one-time startup directory migration (`LegacyV1AutoMigrator`).
- [x] **2.5 Real production v1 migration rehearsal:** Tested `LegacyV1Migrator` + Drift + bundled catalog seed against real Android v1 export (15 custom songs, 13/13 favourites, 8 playlists / 181/181 public refs, 50 history items, 5/5 transpositions, preferences, `deviceId`, 0 warnings) and added tracked `flutter/test/fixtures/v1/2026-12-13-customsongs.json` fixture.

## 3. API v2 Client & Offline-First Catalog Sync
- [x] **3.1 API v2 `Dio` client:** Base URL `https://songbook.igrek.dev/api/v2`, `X-Songbook-Device-Id` / `X-Auth-Token` interceptors, and structured error handling (`410 resync_required`, `429 rate_limited`).
- [x] **3.2 Bundled offline catalog seed:** `scripts/generate_seed.py` (`make fl-seed-catalog`) generating `flutter/assets/seed/catalog.json.gz` for instant offline first launch.
- [x] **3.3 Incremental revision-cursor sync:** Manifest check, paginated snapshot/changes (`/api/v2/catalog/changes`), `410` full-resync recovery, silent startup sync, and automatic legacy public ID -> UUID remapping.

## 4. Pure-Dart Chord Engine & Guitar Tabs
- [x] **4.1 Syntax, 6 notations & parser:** English, German, German-is, Dutch, Japanese, Solfege notations, 90+ chord suffixes, `falseFriends`, `LyricsExtractor`, and `ChordParser`.
- [x] **4.2 Transposer, key detector & notation converter:** `ChordsTransposer`, `KeyDetector`, `UniqueChordsFinder`, and `ChordsRenderer`.
- [x] **4.3 Arranger & line wrapper:** All 5 display styles (`ChordsAbove`, `ChordsInline`, `ChordsAlignedRight`, `ChordsOnly`, `LyricsOnly`), `DoubleLineWrapper` (`↵`), `trimWhitespaces`, and horizontal unwrapped mode.
- [x] **4.4 Mixed chords/lyrics + guitar tabs:** `{section:tab}` / `{sot}` monospace non-wrapping tab blocks with horizontal scrolling and transposition safety.

## 5. Catalog Discovery, Library & Playlists
- [x] **5.1 Discovery tabs (`Top`, `Search`, `Artists`, `Latest`):** Continue-last-song bar, instant diacritic-folded full-text search with metadata filters (dynamic languages, key, tabs, strumming, tag), M2M artist grouping, and pull-to-refresh sync.
- [x] **5.2 Library & Playlists:** `Favourites`, `History` (last 50), `Random Song` (respecting filters), `Playlists` CRUD with drag-and-drop song/playlist reordering and multi-select fill screen, Song Info sheet (with YouTube search link), and graceful handling of deleted public songs.

## 6. Song Preview, Autoscroll, Vector Diagrams & Strumming
- [x] **6.1 Song Preview canvas & controls:** `CustomPainter` lyrics renderer, debounced pinch-to-zoom, playlist/random horizontal swipe, fullscreen toggle, multi-version switcher, and customizable top bar actions.
- [x] **6.2 Titled action panels & Quick Settings:** Docked non-blocking **Transpose**, **Autoscroll**, and **SongCast** panels + modal **Quick Settings** sheet (style, lyrics toggle, instrument, font size, theme).
- [x] **6.3 5-state eye-focus autoscroll:** `OFF` / `WAITING` / `SCROLLING` / `ENDING` / `NEXT_SONG_COUNTDOWN`, manual speed nudge, per-song speed metadata, `autoscrollAutostart`, and `autoscrollForwardNextSong`.
- [x] **6.4 Vector chord diagrams, browser & detector:** Custom-painted vertical/horizontal Guitar (~3000 voicings), Ukulele (192), Mandolin (192), and Piano diagrams; Chord Browser by root note; interactive fretboard Chord Detector (Guitar/Ukulele/Mandolin).
- [x] **6.5 Strumming pattern player:** Collapsible preview strumming bar with visual beat cursor + synthesized audio (Web Audio API on Web, `AudioTrack` on Android).

## 7. Custom Songs, Editor, Bulk ZIP, AI Helper & Unified Sync
- [x] **7.1 Folders & local version history:** File-manager folders in `My Songs` + rolling 10-snapshot local version history per song with diff view and one-tap restore.
- [x] **7.2 Song Editor & all 11 chord tools:** Monospace editor, collapsible structured metadata card, artist autocomplete, debounced manual-typing Undo/Redo, Live Preview / desktop split-pane, all 11 `ChordsEditorTransformer` tools, `[` splitter, `<`/`>` cursor controls, and `PopScope` unsaved-changes guard.
- [x] **7.3 File import/export, PDF import, bulk ZIP & multi-select:**
  - Single-song `.txt`/`.cho`/`.chordpro` import/export with embedded `{title}`/`{artist}`/metadata headers and OS-safe `"Artist - Title.txt"` filenames, plus pure-Dart PDF text import (`PdfTextExtractor`).
  - Bulk ZIP export/import of selected or all custom songs (`SongTextCodec.exportSongsZip` / `importSongsZip`) via Android SAF (local or Google Drive), Web download/upload, and Linux filesystem.
  - Multi-select mode (long-press or menu -> Select songs, tri-state folder checkboxes) with bulk ZIP export and confirmed bulk delete recording LWW sync tombstones.
- [x] **7.4 Interactive Editor Tutorial & AI Helper:** Illustrated "Every Breath You Take" chord format guide + AI Helper sheet (zero-config Smart Prompt Builder + optional BYOK Gemini API formatter).
- [x] **7.5 Unified Google Drive Backup & CrossTrack Sync (`songbook-api` + Flutter):**
  - Backend stateless OAuth proxy (`GET /api/v2/drive/oauth/config`, `POST /api/v2/drive/oauth/exchange`, `POST /api/v2/drive/oauth/refresh`) holding client credentials in server env with zero DB storage.
  - Unified `Songbook/songbook-backup-v2.json` via `drive.file` + `appProperties` tags (survives folder moves/renames), per-song LWW CRDT merge with tombstones (`localTrash`, `deletedPlaylists`, `deletedFavourites`), automatic conflict snapshots, 5s debounced auto-sync, inline **Sync now**, and Live Drive `.txt` Song Editor.
  - Local SAF/Linux folder auto-backup + optional 24h **CrossTrack** guest sync (`/api/v2/editor` + `?crosstrack=` deep-link).

## 8. Sharing, SongCast v2 & Slides Mode
- [x] **8.1 Unified sharing (`/api/v2/shares`):** 30-day short links (`https://songbook.igrek.dev/s/{short_id}`) for songs and playlists, native Android/Web share sheet, incoming preview/save screen, and legacy `/song?d=` protobuf decoder.
- [x] **8.2 SongCast v2 realtime & backend room links:**
  - Backend `GET /c/{short_id}` room deep link + `CastStreamer` cross-thread WebSocket queue fix.
  - Raw WebSocket client with backoff, heartbeat, 404 expiry handling, foreground lifecycle resync, `/cast/rejoin`, member chips + Promote to Presenter, Account nickname default, shared playlist queue, and full Presenter/Spectator **Slides mode** (`SLIDES_1/2/4/8`).

## 9. Account, Feedback Inbox, Proposals, Settings, Admin & Localization
- [x] **9.1 Account profile & nickname:** Device-bound account (`POST /api/v2/accounts`, `PATCH /accounts/me`), random `Adjective Animal` default nickname, and GDPR account deletion.
- [x] **9.2 Two-way Feedback Inbox & Slack digest:** Threaded inbox with startup unread badge, reply/mark-read/delete UI, plus backend `send_slack_digest` daily digest command in `songbook-api`.
- [x] **9.3 Song Proposals:** Submit custom songs or official song improvements (`original_song_id`) with chord validation + **My Proposals** list with line-by-line diff.
- [x] **9.4 Hierarchical Settings & EN/PL localization:** 6 searchable drill-down Settings categories, `AppStrings` + `flutter_localizations` runtime English/Polish switcher, and first-run locale chord notation default.
- [x] **9.5 Admin Panel & safe Secret Commands:** Hidden-until-signed-in 3-tab Admin Panel (Proposals diff/review, full Catalog song edit/delete + context-menu shortcut, Feedback moderation with status filters), safe `SecretCommander`, and in-memory `logs` viewer.

## 10. Platform Hooks, Web PWA, Android TV & Live Server Setup
- [x] **10.1 Android native Kotlin hooks & Web/TV polish:** Zero-plugin `MainActivity.kt` (Wake lock, Volume keys, Headset `MediaSession`, App Links, SAF folder, text & binary file open/save, `ACTION_SEND`, `ACTION_VIEW`, `AudioTrack` strumming), Web Wake Lock & Blob I/O, Android TV `LEANBACK_LAUNCHER` + banner, Desktop/Web/TV keyboard shortcuts + `?` cheatsheet, adaptive/monochrome launcher icon.
- [x] **10.2 F-Droid prep & PWA backend mount:** Fastlane `en-US` + `pl-PL` metadata + 6 screenshots + `make fl-fdroid-check`; `songbook-api` `/app/` static PWA mount (`make fl-web-sync-api`) and `/.well-known/assetlinks.json` (preserving legacy `/ui/`).
- [x] **10.3 Google Cloud OAuth 2.0 Client & live server activation:** Created `songbook-v2` Web OAuth Client (`drive.file` scope, published to Production, redirect URIs `https://songbook.igrek.dev/app/`, `http://127.0.0.1:8080/app/`, `http://127.0.0.1:8765/oauth/callback`), configured credentials in server env (outside git), deployed `songbook-api` + `/app/` to production, and verified live `/api/v2/drive/oauth/config` (`HTTP 200`, `enabled: true`).
- [x] **10.4 Android package ID switch & release signing:** Moved legacy v1 app to `igrek.songbook.v1`, switched v2 to `igrek.songbook` (`versionCode 2000`), wired `.keystore.properties` release signing in `flutter/android/app/build.gradle.kts`, and deployed both side-by-side onto Android test device (in-place upgrade preserving v1 `/data/data/igrek.songbook/files/`).

- [x] **10.5 Slack daily digest webhook & built-in scheduler:** Configured `SLACK_DIGEST_WEBHOOK_URL` and `SLACK_DIGEST_TIME` in `songbook-api`'s built-in scheduler, deployed to production, and verified live delivery (`HTTP 200`).

## 11. Final Verification, Store Release & Decommissioning
- [x] **11.1 Deploy latest updates (bulk ZIP, multi-select, v1 icon, blue top bar, Polish i18n, Web OAuth redirect):**
  - Published updated Web PWA bundle to `https://songbook.igrek.dev/app/` (`make fl-web-deploy`).
  - Built and installed updated release-signed `igrek.songbook` APK onto Android test device.
- [ ] **11.2 Live end-to-end smoke testing (Android, Web PWA & Linux):**
  - Open upgraded `igrek.songbook` on Android test device and confirm automatic v1 -> v2 startup migration (verify songs, favourites, playlists, preferences, and `logs` via Secret command).
  - Smoke-test Google Drive sign-in, debounced auto-sync, **Sync now**, folder move/rename resilience, and Live Drive `.txt` editing across `https://songbook.igrek.dev/app/`, Android, and Linux desktop (`make fl-linux-run`).
  - Smoke-test multi-select bulk delete and ZIP export/import (local storage and Google Drive via Android SAF picker).
- [ ] **11.3 Production Admin token on production server:**
  - Create scoped production admin token (`manage.py create_admin_token`) and verify in-app Admin Panel login.
- [ ] **11.4 Google Play Store & F-Droid release:**
  - Update Google Play Console declarations (**No ads**, **No in-app purchases**, updated Data Safety form with zero Crashlytics/Analytics) and publish `igrek.songbook` v2.
  - Submit F-Droid build recipe (`fdroiddata`) using `fastlane/metadata/android/` and `scripts/fdroid_check.py`.
- [ ] **11.5 Legacy UI & backend decommissioning (after v2 adoption stabilizes):**
  - Remove legacy React `/ui/*` editor/cast templates from `songbook-api`.
  - Decommission `chords.igrek.dev`, `antechamber.igrek.dev`, and `feedback.igrek.dev` and purge legacy user data dumps.

## 12. Post-MVP Roadmap (Optional / Future)
- [ ] **12.1 Public Incubator & proposal remarks:** Add `GET /api/v2/proposals/public`, `ProposalRemark` model (`POST/GET /proposals/{id}/remarks`), and `rejection_reason` in `songbook-api` + Flutter UI.
- [ ] **12.2 Top Uploaders leaderboard:** Add `GET /api/v2/catalog/contributors` aggregating approved proposals per opt-in `Account.display_name` + ranking UI.
- [ ] **12.3 Community Top Songs voting:** Add `POST /api/v2/catalog/votes` (deduplicated per device, 90-day TTL) + admin `Song.rank_modifier` + periodic rank recomputation.
- [ ] **12.4 Songs Portal (Web SEO):** Add SSR/OpenGraph pages at `songbook.igrek.dev/songs/{id}` with structured metadata (`album`, `year`, `youtube_url`) linking into `/app/`.
- [ ] **12.5 Optional UX extras:** "My Shares" revocation list UI, Android `ACTION_SEND`/`.txt` `ACTION_VIEW` intent filters, and Linux desktop native file chooser dialog.
