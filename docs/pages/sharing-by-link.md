# Sharing Songs & Playlists

Share individual songs (official or custom from **My Songs**) or entire playlists (including any custom songs inside them) with bandmates or friends using a single link.

## How to Share

- **Song**: Open a song's vertical 3-dot menu (or Song Preview's 3-dot menu) and tap **Share**.
- **Playlist**: Open any custom playlist's 3-dot menu (or playlist header) and tap **Share**. (The automatic **Favorites** playlist cannot be shared directly: copy songs into a named playlist to share a setlist.)

From the Share dialog, choose **Copy link** or **Share** (your device's native share sheet). Sharing custom songs or playlists uses Google Drive links; if you are not signed in yet, Songbook directs you to **Settings > Sync & Data** to connect Google Drive first.

## How Share Links Work (Stateless & Revocable)

Songbook does **not** store your private shared songs on Songbook servers:

1. **Google Drive short links (`https://songbook.igrek.dev/s2/<id>`)**: Songbook saves a public read-only snapshot in your `Songbook/Shares/` Drive folder and reuses the same link automatically if the content has not changed (deterministic content hash). Anyone can open the link in Songbook (Web, Android, or iOS) without needing a Google account.
2. **Self-contained compressed links (`https://songbook.igrek.dev/s#SB1:...`)**: Used as a fallback for public song links or when Drive sharing is unavailable, encoding the share directly in the URL fragment.

You can inspect all active Drive shares (date created, type, and title) and **revoke** any link at any time under **Settings > Sync & Data > Shared resources**.

## Opening & Saving Shared Links

- **Shared song**: Opens straight into a full-featured **Song Preview** with Transpose, Autoscroll, Chord Diagrams, and Quick Settings (its source is shown as `Ephemeral` in Song Info). Tap **Save a personal copy** in the 3-dot menu if you want to keep it in **My Songs**.
- **Shared playlist**: Opens as a full playlist view with normal app navigation so you can browse and play every song immediately, or tap **Save playlist** to import the setlist (and any custom songs inside it) into your library without creating duplicates.
