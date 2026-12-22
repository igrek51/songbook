# Songbook

![Songbook Banner](./docs/gfx/banner.png)

<div align="center">

[![Open Web App](https://img.shields.io/badge/Web%20App-songbook.igrek.dev-2563eb?style=for-the-badge)](https://songbook.igrek.dev/app/)
[![Google Play](https://img.shields.io/badge/Google%20Play-Download-16a34a?style=for-the-badge&logo=google-play&logoColor=white)](https://play.google.com/store/apps/details?id=igrek.songbook)
[![Documentation](https://img.shields.io/badge/Manual-Docs-0ea5e9?style=for-the-badge&logo=materialformkdocs&logoColor=white)](https://igrek51.github.io/songbook)
[![GitHub Release](https://img.shields.io/github/v/tag/igrek51/songbook?label=Release&sort=semver&style=for-the-badge)](https://github.com/igrek51/songbook)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-64748b?style=for-the-badge)](./LICENSE)

**Free, ad-free, open-source song lyrics and chords viewer for guitar, ukulele, mandolin, piano, and singing.**

[Try Web App (PWA)](https://songbook.igrek.dev/app/) · [Google Play](https://play.google.com/store/apps/details?id=igrek.songbook) · [User Manual](https://igrek51.github.io/songbook) · [Chord Format Guide](https://igrek51.github.io/songbook/chord-format/)

</div>

## Why Songbook?

Most chord apps lock basic features behind subscriptions, ads, and online-only paywalls. **Songbook** is an offline-first, 100% free and open-source app built for real rehearsals, campfires, jam sessions, and stage gigs:

- **Zero ads, zero subscriptions.**
- **Community-created song database** that works completely offline, with fast full-text search across titles, artists, and lyrics — plus built-in proposals so anyone can contribute new songs or chord fixes.
- **Runs everywhere** from a single Flutter codebase: **Web (PWA)**, **Android**, **iOS**, **Android TV**, and **Linux Desktop**.

## Key Features

### Read & Perform Live
- **5 chord display styles**: Inline chords, Chords above lyrics, Aligned right, Chords only, or Lyrics only.
- **Instant Transpose & Capo**: Shift any song to any key, see the auto-detected musical key, set a Capo reminder, and save preferred key/capo per song.
- **Smooth Autoscroll**: Fine-grained speed control, eye-focus reading line, per-song speed memory, fullscreen mode, wake lock, and hardware controls (volume keys, keyboard, D-pad, headset button, external pedal).
- **6 chord notations**: English (`Am Bb B C`), German (`a b H C` / `Fis`), Dutch, Solfege (`Do Re Mi`), and Japanese.

### Learn, Practice & Tune
- **Interactive Chord Diagrams**: Multiple voicings for **Guitar**, **Ukulele**, **Mandolin**, and **Piano**, with tap-to-play guitar audio preview.
- **Reverse Chord Detector**: Tap frets on an interactive fretboard or keys on a 2-octave piano to identify any chord shape.
- **Real-Time Chromatic Tuner**: Live microphone pitch graph with cent offset, Hz readout, and notation-aware note names for any instrument or tuning.
- **Strumming Patterns**: Visual rhythm patterns with optional beat playback.

### Play Together & Own Your Library
- **SongCast (Live Jam Mode)**: Share your current song, transposition, slides/scroll position, and live playlist queue with friends over WebSockets in real time.
- **My Songs & Chord Editor**: Organize custom songs into folders, format lyrics with built-in chord tools, propose songs to the community catalog, import `.txt` / `.pdf` / `.zip`, and keep local edit history.
- **Cloud Sync & Portable Backups**: Sync custom songs, playlists, favorites, and preferences automatically via your own **Google Drive** (`Songbook/` folder), export/import bulk `.zip` or `.json` backups, or enable automatic local folder backup.
- **Share by Link**: Share songs and playlists with friends via links backed by your Google Drive or self-contained share links, without storing private libraries on Songbook servers.

---

## Screenshots

### Mobile

| Song Preview | Transpose & Capo | Chord Diagrams | Chromatic Tuner |
| :---: | :---: | :---: | :---: |
| [![Song Preview](./docs/pages/assets/screenshots/song-preview.png)](./docs/pages/assets/screenshots/song-preview.png) | [![Transpose & Capo](./docs/pages/assets/screenshots/transpose.png)](./docs/pages/assets/screenshots/transpose.png) | [![Chord Diagrams](./docs/pages/assets/screenshots/chord-diagrams.png)](./docs/pages/assets/screenshots/chord-diagrams.png) | [![Chromatic Tuner](./docs/pages/assets/screenshots/tuner.png)](./docs/pages/assets/screenshots/tuner.png) |

| Autoscroll | SongCast Live Jam | Top Songs & Search | Reverse Chord Detector |
| :---: | :---: | :---: | :---: |
| [![Autoscroll](./docs/pages/assets/screenshots/autoscroll.png)](./docs/pages/assets/screenshots/autoscroll.png) | [![SongCast](./docs/pages/assets/screenshots/song-cast.png)](./docs/pages/assets/screenshots/song-cast.png) | [![Top Songs](./docs/pages/assets/screenshots/top-songs.png)](./docs/pages/assets/screenshots/top-songs.png) | [![Chord Detector](./docs/pages/assets/screenshots/chord-detector.png)](./docs/pages/assets/screenshots/chord-detector.png) |

### Desktop & Tablet

| Song Preview (Wide) | Chord Diagrams (Wide) |
| :---: | :---: |
| [![Desktop Song Preview](./docs/pages/assets/screenshots/song-preview-desktop.png)](./docs/pages/assets/screenshots/song-preview-desktop.png) | [![Desktop Chord Diagrams](./docs/pages/assets/screenshots/chord-diagrams-desktop.png)](./docs/pages/assets/screenshots/chord-diagrams-desktop.png) |

---

## Platforms

| Platform | How to get it |
|---|---|
| **Web App / PWA** | Open [songbook.igrek.dev/app/](https://songbook.igrek.dev/app/) in any browser on Desktop, Android, or iOS and install to your home screen or desktop for offline use. |
| **Android (Phone, Tablet, TV)** | Download free from [Google Play](https://play.google.com/store/apps/details?id=igrek.songbook) or build the 100% FOSS APK from source. |
| **Linux Desktop** | Build and run locally from `flutter/` (`make fl-linux-run`). |

---

## Video Demo

[![Songbook Demo](https://img.youtube.com/vi/VMsKZNkbl3A/0.jpg)](https://www.youtube.com/watch?v=VMsKZNkbl3A)

---

## Documentation & Contributing

- **User Manual**: [https://igrek51.github.io/songbook](https://igrek51.github.io/songbook)
- **Chord Format Specification**: [https://igrek51.github.io/songbook/chord-format/](https://igrek51.github.io/songbook/chord-format/)
- **Source Code & Issues**: [https://github.com/igrek51/songbook](https://github.com/igrek51/songbook)

Contributions, bug reports, translations, and song proposals are welcome.

## License

Published under the [GNU General Public License v3.0](./LICENSE).
See [Copyright Notices](./docs/pages/develop/copyright-notices.md).
