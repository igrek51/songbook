# Sharing Songs & Playlists

Share individual custom songs or entire playlists (including any custom songs inside them) with bandmates or friends using a single link.

## How to Share

- **Song**: Open a song's 3-dot menu (or Song Preview menu) and tap **Share**.
- **Playlist**: Open any custom playlist's 3-dot menu (or playlist header) and tap **Share**. (The automatic **Favorites** playlist cannot be shared directly -- copy songs into a named playlist to share a setlist.)

From the Share dialog you can **Copy link** or open your device's native **Share** sheet.

## How Share Links Work (Stateless & Permanent)

Songbook does **not** store your private shared songs on Songbook servers:

1. **Google Drive short links (`https://songbook.igrek.dev/s2/<id>`)**: When connected to Google Drive, Songbook saves a public read-only snapshot in your `Songbook/Shares/` Drive folder and reuses the same link automatically if the content has not changed (deterministic content hash). Anyone can open the link in Songbook (Web or Android) without needing a Google account.
2. **Self-contained compressed links (`https://songbook.igrek.dev/s#SB1:...`)**: If you are not signed in to Google Drive (or prefer zero cloud storage), Songbook compresses the song or playlist directly inside the URL fragment.

## Opening & Saving Shared Links

When someone opens your link in Songbook, they can immediately view and play the shared song or playlist, and tap **Save locally** to add it to their own **My Songs** or **Playlists** (Songbook automatically checks content hashes to avoid duplicates).
