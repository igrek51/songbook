# Songbook

![Songbook Banner](./docs/gfx/banner.png)

<div align="center">

[![Open Web App](https://img.shields.io/badge/Web%20App-songbook.igrek.dev-2563eb?style=for-the-badge)](https://songbook.igrek.dev/app/)
[![Google Play](https://img.shields.io/badge/Google%20Play-Download-16a34a?style=for-the-badge&logo=google-play&logoColor=white)](https://play.google.com/store/apps/details?id=igrek.songbook)
[![F-Droid](https://img.shields.io/badge/F--Droid-Download-1976D2?style=for-the-badge&logo=f-droid&logoColor=white)](https://f-droid.org/packages/igrek.songbook/)
[![Documentation](https://img.shields.io/badge/Manual-Docs-0ea5e9?style=for-the-badge&logo=materialformkdocs&logoColor=white)](https://igrek51.github.io/songbook)
[![GitHub Release](https://img.shields.io/github/v/tag/igrek51/songbook?label=Release&sort=semver&style=for-the-badge)](https://github.com/igrek51/songbook)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-64748b?style=for-the-badge)](./LICENSE)

Free, open-source song lyrics and chords viewer for guitar, ukulele, mandolin, piano, and singing.

[Website](https://songbook.igrek.dev/) · [Web App](https://songbook.igrek.dev/app/) · [Google Play](https://play.google.com/store/apps/details?id=igrek.songbook) · [F-Droid](https://f-droid.org/packages/igrek.songbook/) · [Manual](https://igrek51.github.io/songbook) · [Chord Format](https://igrek51.github.io/songbook/chord-format/)

</div>

## Chief Weapons

- Community-built song database that works offline, with search by title, artist, or lyrics
- Propose new songs and chord fixes directly from the app
- 5 chord display styles: inline, chords above lyrics, aligned right, chords only, lyrics only
- Transposition with key detection, capo indicator, and per-song saved key
- Autoscroll with adjustable speed, eye-focus line, fullscreen, and pedal/volume-key controls
- 6 chord notations: English, German (F# and Fis), Dutch, Solfege, and Japanese
- Chord diagrams for guitar, ukulele, mandolin, and piano with tap-to-play audio
- Reverse chord detector (fretboard and piano keyboard)
- Chromatic microphone tuner for any instrument or tuning
- Strumming pattern player
- SongCast for sharing the active song, transpose, slides, and playlist queue over the network
- Custom songs in folders, built-in chord editor, TXT/PDF/ZIP import, and local edit history
- Google Drive sync for custom songs, playlists, favorites, and settings, plus JSON/ZIP/folder backups
- Share custom songs and playlists by link
- No ads, no subscriptions, no tracking
- Runs on Web (PWA), Android, iOS (via browser install), Android TV, and Linux

## Screenshots

### Mobile

| Song Preview | Transpose & Capo | Chord Diagrams | Chromatic Tuner |
| :---: | :---: | :---: | :---: |
| [![Song Preview](./docs/pages/assets/screenshots/song-preview.png)](./docs/pages/assets/screenshots/song-preview.png) | [![Transpose & Capo](./docs/pages/assets/screenshots/transpose.png)](./docs/pages/assets/screenshots/transpose.png) | [![Chord Diagrams](./docs/pages/assets/screenshots/chord-diagrams.png)](./docs/pages/assets/screenshots/chord-diagrams.png) | [![Chromatic Tuner](./docs/pages/assets/screenshots/tuner.png)](./docs/pages/assets/screenshots/tuner.png) |

| Autoscroll | SongCast | Top Songs & Search | Chord Detector |
| :---: | :---: | :---: | :---: |
| [![Autoscroll](./docs/pages/assets/screenshots/autoscroll.png)](./docs/pages/assets/screenshots/autoscroll.png) | [![SongCast](./docs/pages/assets/screenshots/song-cast.png)](./docs/pages/assets/screenshots/song-cast.png) | [![Top Songs](./docs/pages/assets/screenshots/top-songs.png)](./docs/pages/assets/screenshots/top-songs.png) | [![Chord Detector](./docs/pages/assets/screenshots/chord-detector.png)](./docs/pages/assets/screenshots/chord-detector.png) |

### Desktop & Tablet

| Song Preview | Chord Diagrams |
| :---: | :---: |
| [![Desktop Song Preview](./docs/pages/assets/screenshots/song-preview-desktop.png)](./docs/pages/assets/screenshots/song-preview-desktop.png) | [![Desktop Chord Diagrams](./docs/pages/assets/screenshots/chord-diagrams-desktop.png)](./docs/pages/assets/screenshots/chord-diagrams-desktop.png) |

## Platforms

- Web / iOS / Desktop: open [songbook.igrek.dev/app/](https://songbook.igrek.dev/app/) and install it from your browser
- Android / Android TV: install from [Google Play](https://play.google.com/store/apps/details?id=igrek.songbook) or [F-Droid](https://f-droid.org/packages/igrek.songbook/), or build the FOSS flavor from source
- Linux: run from repo root with `make linux-run`
- Self-hosted backend: run `api/` with Docker Compose (see [api/README.md](./api/README.md))

## Video Demo

[![Songbook Demo](https://img.youtube.com/vi/mUi6JP0hMF0/maxresdefault.jpg)](https://www.youtube.com/watch?v=mUi6JP0hMF0)

## Links

- Website: https://songbook.igrek.dev/
- Web App: https://songbook.igrek.dev/app/
- Manual: https://igrek51.github.io/songbook
- Chord Format Guide: https://igrek51.github.io/songbook/chord-format/
- Backend API: [api/README.md](./api/README.md) · [API v2 spec](./api/docs/API_V2.md)
- Issues: https://github.com/igrek51/songbook/issues

## License

[GPL-3.0](./LICENSE) · [Copyright Notices](./docs/pages/develop/copyright-notices.md)
