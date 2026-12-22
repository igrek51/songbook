# Open-Source Stack

Songbook v2 is built as a single, 100% Free & Open-Source (GPL-3.0) cross-platform Flutter application with **zero ads, zero tracking, and zero Firebase/Crashlytics** (with a dedicated F-Droid compliant `foss` flavor containing zero proprietary Google Play SDKs).

## Application Stack (Flutter)

- [Flutter](https://flutter.dev/) & [Dart](https://dart.dev/) -- single codebase targeting Web (PWA), Android, iOS (PWA), Android TV, and Linux Desktop
- [Riverpod](https://riverpod.dev/) -- reactive state management
- [go_router](https://pub.dev/packages/go_router) -- declarative routing & deep linking
- [Drift](https://drift.simonbinder.eu/) & [SQLite](https://www.sqlite.org/) -- offline-first local storage (native SQLite on Android/Linux, WASM + IndexedDB on Web)
- [Dio](https://pub.dev/packages/dio) -- HTTP API client
- [web_socket_channel](https://pub.dev/packages/web_socket_channel) -- SongCast real-time WebSockets
- [archive](https://pub.dev/packages/archive) -- gzip seed decompression, ZIP export/import, and legacy `.bak` migration
- [crypto](https://pub.dev/packages/crypto) & [encrypt](https://pub.dev/packages/encrypt) -- deterministic hashing, PKCE OAuth, and legacy `.bak` decryption
- [Google Drive REST API](https://developers.google.com/drive/api) -- user-owned cloud backup via pure OAuth 2.0 PKCE (no Play Services SDK)
- **Bundled FOSS Fonts**: Roboto, Roboto Mono, Noto Serif (Apache-2.0 / OFL)
- **Material Design Icons** (Apache-2.0)

## Documentation & Tooling

- [MkDocs](https://www.mkdocs.org/) & [Material for MkDocs](https://squidfunk.github.io/mkdocs-material/)
- [Python](https://www.python.org/) & [FastAPI](https://fastapi.tiangolo.com/) / [Django](https://www.djangoproject.com/) (backend catalog & SongCast API)

See [Licenses & Notices](./copyright-notices.md).
