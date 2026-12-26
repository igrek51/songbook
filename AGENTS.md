# AI Agent Guide for Songbook

Welcome! This repository contains the **Songbook v2 Flutter app** (`flutter/`), the **backend API server** (`api/`), and the legacy **Android Kotlin app** (`app/`).

> **Public-repo hygiene:** Never commit secrets, keystores, API tokens, or proprietary Google Play config files (`google-services.json`, `.keystore.properties`, `*.jks`). Personal phone backups belong in gitignored `local_backups/`.

---

## Repository Layout

| Path | Role |
|---|---|
| `flutter/` | **Songbook v2** - Flutter app targeting **Web/PWA (primary)**, Android (`igrek.songbook`, `versionCode 2000+`), Linux Desktop (dev), and Android TV. |
| `api/` | **Backend API v2** - FastAPI + Django + SQLite server (`api/docs/API_V2.md`), self-hostable via Docker Compose. |
| `app/` | Legacy Android v1 app (`igrek.songbook.v1` for side-by-side testing). Keep intact as reference for v1 data formats during cutover. |
| `docs/v2/` | v2 specifications: `implementation-plan.md` (chronological step-by-step Todo plan). |
| `docs/pages/` | User manual & Chord Format Specification (`chord-format.md`). |
| `fastlane/` | F-Droid / Play Store metadata (`en-US` and `pl-PL`) and phone screenshots. |
| `scripts/` | Utility scripts (`web_screenshots.py`, `sync_pwa_to_api.py`, `fdroid_check.py`, `generate_seed.py`). |

---

## Songbook v2 Architecture (`flutter/lib/`)

Keep everything in one Flutter app with feature folders and platform differences behind interfaces:

- `app/` - Bootstrap (`app.dart`), `go_router` (`router.dart`), Material 3 themes (`theme.dart`), responsive shell (`app_shell.dart`: bottom `NavigationBar` on mobile, `NavigationRail` on tablet/desktop, `NavigationDrawer` for secondary routes).
- `core/` - Pure Dart models, API v2 `dio` client, pure Dart chord engine (`core/chords/` - zero Flutter UI imports), storage/migration interfaces (`CatalogStore`, `UserDataStore`), offline seed loader (`assets/seed/catalog.json.gz`), `AppLogBuffer`.
- `features/` - `catalog/`, `preview/`, `editor/`, `cast/`, `account/`, `settings/`, `admin/`, `secret/`.
- `platform/` - Conditional native/web wrappers (`window_setup.dart`, wake lock, media buttons, deep links, text/binary file I/O & SAF backup, secure KV, pure-OAuth2 Drive loopback/web helpers, strumming audio).

### Key Confirmed Decisions
- **Stack:** `flutter_riverpod` (v3 `Notifier`/`NotifierProvider`), `go_router`, `drift` (`drift_flutter` for SQLite on Android/Linux and WASM/IndexedDB on Web), `dio`, `web_socket_channel`, `archive`.
- **Backend API v2:** `https://songbook.igrek.dev/api/v2` (canonical contract in `api/docs/API_V2.md`).
  - Device auth header: `X-Songbook-Device-Id` (never log or put in URLs; unique per device).
  - Admin auth header: `X-Auth-Token` (scoped DB token).
  - Offline catalog seed: bundled `flutter/assets/seed/catalog.json.gz` (~1.5 MB) hydrated on first launch, then incrementally synced via `/api/v2/catalog/changes` (revision cursor).
  - SongCast realtime: raw WebSocket at `/api/v2/cast/{short_id}/events/ws` (no Socket.IO) + room deep link `/c/{short_id}`.
  - Shares: `/api/v2/shares` (`https://songbook.igrek.dev/s/{short_id}`, 30-day TTL).
  - Stateless Drive OAuth proxy: `/api/v2/drive/oauth/{config,exchange,refresh}` holding `GOOGLE_DRIVE_CLIENT_ID`/`SECRET` in server env (outside git) with zero DB storage.
- **Sync & Backup Strategy:** Unified user-owned Google Drive file (`Songbook/songbook-backup-v2.json` via `drive.file` scope + `appProperties` tags for move/rename resilience) with per-song LWW CRDT conflict resolution, deletion tombstones, debounced auto-sync, and immediate "Sync now" across Web/Android/Linux; local SAF folder auto-backup for offline/F-Droid users; bulk ZIP export/import of `"Artist - Title.txt"` files; optional 24h **CrossTrack** guest sync via `/api/v2/editor`.
- **Web PWA Deployment:** Served at `https://songbook.igrek.dev/app/` (`--base-href=/app/`), keeping legacy `/ui/` intact until full cutover.
- **F-Droid Compliance:** 100% FOSS (GPL-3.0). Zero AdMob, zero Play Billing, zero Firebase/Crashlytics, zero Google Play Services SDKs. Bundle only FOSS fonts (`Roboto`, `RobotoMono`, `NotoSerif`). Release signing reads `flutter/android/key.properties` or falls back to root `.keystore.properties` (both gitignored).
- **UX & Visual Conventions:**
  - 5 primary tabs (`Top`, `Search`, `Artists`, `Latest`, `My Songs`) + drawer (`Playlists`, `Favourites`, `History`, `SongCast`, `Chord Diagrams`, `Feedback`, `Settings`, hidden-until-signed-in 3-tab `Admin`).
  - Dark-first Material 3 theme + Light mode + Pure Black (AMOLED) toggle; English & Polish UI localization (`AppStrings` + `flutter_localizations`).
  - Docked non-blocking bottom bars on Song Preview for Transpose, Autoscroll, and SongCast; modal sheets for Quick Settings and vertical-default vector Chord Diagrams; collapsible Strumming Pattern bar.
  - File-manager folders + multi-select bulk ZIP export / delete in `My Songs`; 6 searchable drill-down Settings categories.

---

## Common Commands (`Makefile`)

Always prefer fast local verification (unit/widget/golden tests + Web/Linux) before touching an Android device:

```bash
make fl-analyze          # Static analysis (dart analyze --fatal-infos)
make fl-test             # Run all Flutter unit, widget, and golden tests
make fl-test-golden      # Update golden PNG snapshots in flutter/test/golden/goldens/
make fl-fdroid-check     # Verify 100% FOSS / F-Droid compliance & Fastlane metadata
make fl-seed-catalog     # Refresh bundled offline catalog seed (assets/seed/catalog.json.gz)
make fl-web-build        # Release web build with --base-href=/app/
make fl-web-serve        # Serve built web app locally at http://127.0.0.1:8080/app/
make fl-web-screenshots  # Capture headless Chrome mobile & desktop PNGs into flutter/build/screenshots/
make fl-web-sync-api     # Build release Web PWA and sync into api/static/app/ (gitignored)
make fl-web-deploy       # Build PWA, sync to api/static/app/, and deploy via api/deploy/deploy_pwa.sh
make fl-api-deploy       # Build and deploy API server via api/deploy/deploy.sh (uses DEPLOY_CONFIG_FILE or api/deploy/deploy.env)
make fl-linux-run        # Launch Linux desktop dev window (450x800; Ctrl+Shift+W toggles desktop width)
make fl-apk-debug        # Build debug Android APK (igrek.songbook)
make fl-apk-release      # Build release Android APK (igrek.songbook, signed if keystore present)
make fl-apk-install      # Install built release APK on connected Android device (no auto-launch)
make fl-android-deploy   # Build release APK and install on connected Android device (no auto-launch)
make fl-android-run      # Build release APK, install, and launch on connected Android device
```

Legacy Android v1 targets remain unchanged (`make build`, `make test`, `make install` for `igrek.songbook.v1`).

---

## Coding Conventions

- Keep implementations minimal, idiomatic, and low-maintenance; avoid unnecessary codegen or dependencies.
- Keep `core/chords/` pure Dart so every chord parser/transposer/arranger test runs in milliseconds without a widget tree.
- Use `package:material_ui/material_ui.dart` (Flutter 3.50+ replaces deprecated `package:flutter/material.dart`).
- Follow `flutter/analysis_options.yaml` strictly (single quotes, `prefer_const_constructors`, `strict-casts`, `unawaited_futures`).
- **UI copy & modern UX:** Actively improve phrasing in UI strings and docs so labels, empty states, dialogs, and help text sound clear, concise, and natural rather than repeating legacy v1 wording. Reasonable modern Material 3 UX improvements are encouraged whenever they make flows cleaner without adding bloat; never leak internal phase/dev jargon into user-facing text.
- Add unit/widget tests alongside every task and verify before claiming done.
