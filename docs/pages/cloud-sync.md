# Cloud Backup & Sync

Keep your custom songs, playlists, favorites, and per-song transposition/scroll tweaks synchronized across **Android**, **Web (PWA)**, and **Desktop** -- while staying 100% in control of your data.

## Google Drive Cloud Backup (Recommended)

Songbook stores your backup directly inside **your own Google Drive** (`Songbook/songbook-backup-v2.json`) using minimal `drive.file` access (Songbook can only access files it creates, never the rest of your Drive).

### Setup

1. Open **Settings > Sync & Data > Cloud Backup**.
2. Tap **Sign in** with Google.
3. Enable **Automatic backup & sync** to automatically sync changes after you edit songs, playlists, or favorites.
4. Use **Open Songbook/** right next to **Cloud Backup** anytime to jump straight to your `Songbook/` folder in Google Drive.

### Safe Two-Way Merge (No Data Loss)

When syncing across multiple devices (including your very first sync on a device that already has local songs):

- Songbook fetches the latest cloud backup first and **merges** it with local data rather than blindly overwriting.
- Songs created independently on different devices are combined into one unified library.
- If the same song was edited on two devices before syncing, **Last-Write-Wins** keeps the newest edit and preserves the other version inside the song's **version history** so nothing is ever lost.
- Deletions are tracked with tombstones so deleted songs stay deleted across devices.

### Direct Drive Song Files

From **Settings > Sync & Data > Cloud Backup > Browse & edit Drive songs**, you can also open standalone `.txt` / `.cho` files from your `Songbook/` Drive folder and save edits back in-place.

---

## Offline Backups & v1 Migration

Prefer keeping everything offline without a Google account? Songbook gives you three local options under **Settings > Sync & Data**:

- **Portable JSON backup**: Export or import a single `songbook-backup.json` file (with merge or full restore mode).
- **Local folder auto-backup** (Android SAF / Linux): Pick a local folder (such as a Syncthing or Nextcloud synced directory) to keep `songbook-backup-v2.json` automatically updated.
- **Bulk ZIP export/import**: In **My Songs**, select songs to export/import plain `"Artist - Title.txt"` files in a `.zip` archive.
- **Migrate from Android v1 (`.bak`)**: Import your legacy Songbook v1 `.bak` backup file directly in **Settings > Sync & Data > Import legacy Android v1 backup (.bak)** to bring over all custom songs, playlists, favorites, and transpositions.
