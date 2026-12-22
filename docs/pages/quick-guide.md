# Quick Guide

A short tour of Songbook's layout and everyday workflows.

## 1. Navigation

Songbook uses five bottom tabs on phones (or a left navigation rail on tablets and desktop):

| Tab | What it does |
|---|---|
| **Top** | Most popular songs from the catalog. Use the filter icon in the top bar to pick song languages. |
| **Search** | Instant search across **official songs**, **artists**, and your own **My Songs** -- by title, artist, or lyrics. |
| **My Songs** | Your personal songs organized in folders, with multi-select ZIP export and Google Drive sync. |
| **Playlists** | Custom setlists plus your pinned automatic **Favorites** playlist at the top. |
| **History** | Recently opened songs and artists (automatically deduplicated so the latest visit stays at the top). |

Open the **side drawer** (or desktop quick icons on the navigation rail) for **Latest**, **Artists**, **Random**, **My Proposals**, **SongCast**, **Chord Diagrams**, **Chromatic Tuner**, **Settings**, and **Feedback**.

<div class="sb-screenshot-grid" markdown>

<figure markdown>
[![Top Songs](./assets/screenshots/top-songs.png)](./assets/screenshots/top-songs.png)
<figcaption>Top Songs</figcaption>
</figure>

<figure markdown>
[![Search](./assets/screenshots/search.png)](./assets/screenshots/search.png)
<figcaption>Search by title, artist, or lyrics</figcaption>
</figure>

<figure markdown>
[![Playlists](./assets/screenshots/playlists.png)](./assets/screenshots/playlists.png)
<figcaption>Playlists & pinned Favorites</figcaption>
</figure>

</div>

---

## 2. Reading & Playing a Song

Tap any song to open **Song Preview**. While a song is open, Songbook keeps the screen awake automatically.

- **Pinch** with two fingers to resize the font on the fly.
- **Tap any chord** to hear it strummed on acoustic guitar and inspect its fingering diagram (both behaviors can be toggled in **Settings > Chords**).
- **Tap the song title or artist** in the top bar (or pick **Song info** from any song's 3-dot menu) to open Song Info with clickable artist links and quick copy buttons for title, artist, and song ID.
- **Double-tap** the lyrics area to start or pause Autoscroll.
- **Tap the lyrics area** while the Transpose or Autoscroll panel is open to dismiss the panel cleanly (active autoscrolling keeps running).

Use the **top toolbar** below the header for 1-tap access to **Transpose**, **Autoscroll**, **Chord Diagrams**, **Manage Playlists** (with a subtle badge showing how many playlists & Favorites include the song), **SongCast**, **Fullscreen**, **Quick Settings**, and **Random Song**. When playing inside a playlist, **Random Song** picks another song from the opened playlist by default (configurable in **Settings > Catalog > Random song**). You can customize which shortcuts appear in **Settings > Display > Preview top bar shortcuts**.

[![Quick Settings](./assets/screenshots/quick-settings.png){ .sb-phone-shot }](./assets/screenshots/quick-settings.png)

---

## 3. Customize Look & Chords

Open **Quick Settings** right from Song Preview, or visit **Settings** for full control:

- **Themes**: *Dark Side of the Moon* (Dark, default), *Whiter Shade of Pale* (Light), System, plus **Pure Black (AMOLED)** via the segmented Theme switcher.
- **[Displaying Styles](./displaying-styles.md)**: Chords inline (default), chords above lyrics, aligned right, chords only, or lyrics only.
- **[Chord Notations](./chord-notations.md)**: English (`B, F#`), German (`H, F#` / `H, Fis`), Dutch (`B, Fis`), Solfege (`Do-Re`), or Japanese.
- **Language filter & Catalog refresh**: Remembered across Top, Search, and Catalog settings, with an option in **Settings > Catalog** to refresh the catalog automatically on startup.

[![Settings on Desktop](./assets/screenshots/settings-desktop.png){ .sb-desktop-shot }](./assets/screenshots/settings-desktop.png)

---

## 4. Keep Your Songs Everywhere

1. Write or import personal songs in **[My Songs](./chords-editor.md)**.
2. Connect **Google Drive** in **Settings > Sync & Data > Cloud Sync & Backup** to automatically sync custom songs (`songbook-custom-songs.json`) and settings, playlists, favorites, and per-song preferences (`songbook-settings.json`) across Android, iOS, Web, and Desktop.
3. Prefer offline backups? Export a portable JSON backup, export songs as a `.zip` archive, or configure automatic **Local folder backup** (Android SAF / Linux).

See [Cloud Backup & Sync](./cloud-sync.md) for details.
