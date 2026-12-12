# AI Agent Guide for Songbook

Welcome! This repository contains both the legacy **Android Kotlin app** (`app/`) and the **Songbook v2 Flutter rewrite** (`flutter/`).

> **Public-repo hygiene:** Never commit secrets, keystores, API tokens, or proprietary Google Play config files (`google-services.json`, `.keystore.properties`, `*.jks`).

---

## Repository Layout

| Path | Role |
|---|---|
| `flutter/` | **Songbook v2** — Flutter app targeting **Web/PWA (primary)**, Android (`dev.igrek.songbook`), Linux Desktop (dev), and Android TV. |
| `app/` | Legacy Android v1 app (`igrek.songbook`). Keep intact as reference for chord engine, editor tools, and v1 data formats during the migration. |
| `docs/v2/` | v2 specifications: `implementation-plan.md` (approved phased roadmap). |
| `docs/pages/` | User manual & Chord Format Specification (`chord-format.md`). |
| `scripts/` | Utility scripts (`web_screenshots.py`, `songbook_upload.py`, `ug2songbook.py`). |

---

## Songbook v2 Architecture (`flutter/lib/`)

Keep everything in one Flutter app with feature folders and platform differences behind interfaces:

- `app/` — Bootstrap (`app.dart`), `go_router` (`router.dart`), Material 3 themes (`theme.dart`), responsive shell (`app_shell.dart`: bottom `NavigationBar` on mobile, `NavigationRail` on tablet/desktop, `NavigationDrawer` for secondary routes).
- `core/` — Pure Dart models, API v2 `dio` client, pure Dart chord engine (`core/chords/` — zero Flutter UI imports), storage/migration interfaces (`CatalogStore`, `UserDataStore`).
- `features/` — `catalog/`, `preview/`, `editor/`, `cast/`, `account/`, `settings/`, `admin/`, `secret/`.
- `platform/` — Conditional native/web wrappers (`window_setup.dart`, wake lock, media buttons, deep links, file I/O, secure KV, optional pure-OAuth2 Drive client).

### Key Confirmed Decisions
- **Stack:** `flutter_riverpod` (v3 `Notifier`/`NotifierProvider`), `go_router`, `drift` (`drift_flutter`), `dio`, `web_socket_channel`.
- **Backend API v2:** `https://songbook.igrek.dev/api/v2` (canonical contract in `songbook-api/docs/API_V2.md`).
  - Device auth header: `X-Songbook-Device-Id` (never log or put in URLs).
  - Admin auth header: `X-Auth-Token` (scoped DB token).
  - SongCast realtime: raw WebSocket at `/api/v2/cast/{short_id}/events/ws` (no Socket.IO).
  - Shares: `/api/v2/shares` (`https://songbook.igrek.dev/s/{short_id}`, 30-day TTL).
- **Web PWA Deployment:** Served at `https://songbook.igrek.dev/app/` (`--base-href=/app/`).
- **F-Droid Compliance:** 100% FOSS (GPL-3.0). Zero AdMob, zero Play Billing, zero Firebase/Crashlytics, zero Google Play Services SDKs. Bundle only FOSS fonts (`Roboto`, `RobotoMono`, `NotoSerif`).
- **Sync Strategy:** Hybrid — Google Drive (`Songbook/` via `drive.file` OAuth2) + local SAF folder auto-backup for persistent multi-device data; `/api/v2/editor` (**CrossTrack**) for quick 24h cross-device editing.

---

## Common Commands (`Makefile`)

Always prefer fast local verification (unit/widget/golden tests + Web/Linux) before touching an Android emulator:

```bash
make fl-analyze          # Static analysis (dart analyze --fatal-infos)
make fl-test             # Run all Flutter unit, widget, and golden tests
make fl-test-golden      # Update golden PNG snapshots in flutter/test/golden/goldens/
make fl-web-build        # Release web build with --base-href=/app/
make fl-web-serve        # Serve built web app locally at http://127.0.0.1:8080/app/
make fl-web-screenshots  # Capture headless Chrome mobile & desktop PNGs into flutter/build/screenshots/
make fl-linux-run        # Launch Linux desktop dev window (450x800; Ctrl+Shift+W toggles desktop width)
make fl-apk-debug        # Build debug Android APK (dev.igrek.songbook)
make fl-apk-release      # Build release Android APK (dev.igrek.songbook)
make fl-android-run      # Build release APK, install, and launch on connected Android device
```

Legacy Android v1 targets remain unchanged (`make build`, `make test`).

---

## Coding Conventions

- Keep implementations minimal, idiomatic, and low-maintenance; avoid unnecessary codegen or dependencies.
- Keep `core/chords/` pure Dart so every chord parser/transposer/arranger test runs in milliseconds without a widget tree.
- Use `package:material_ui/material_ui.dart` (Flutter 3.50+ replaces deprecated `package:flutter/material.dart`).
- Follow `flutter/analysis_options.yaml` strictly (single quotes, `prefer_const_constructors`, `strict-casts`, `unawaited_futures`).
- **UI copy & modern UX:** Actively improve phrasing in UI strings and docs so labels, empty states, dialogs, and help text sound clear, concise, and natural rather than repeating legacy v1 wording. Reasonable modern Material 3 UX improvements are encouraged whenever they make flows cleaner without adding bloat; never leak internal phase/dev jargon into user-facing text.
- Add unit/widget tests alongside every task and capture updated screenshots for UI changes.
