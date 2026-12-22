# Cloud Backup & Sync

Keep your custom songs, playlists, favorites, and per-song transposition/scroll preferences synchronized across **Android**, **iOS**, **Web (PWA)**, and **Desktop**, while staying 100% in control of your data.

## Cloud Sync & Backup (Google Drive, Recommended)

Songbook stores your cloud data directly inside **your own Google Drive** (`Songbook/` folder) using minimal `drive.file` access (Songbook can only access files it creates, never the rest of your Drive). Data is split into two files so frequent song edits sync fast and cleanly:

- **`Songbook/songbook-custom-songs.json`**: Your custom songs, folders, and deletion tombstones for cross-device editing.
- **`Songbook/songbook-settings.json`**: App settings, playlists, favorites, and per-song key/capo/speed preferences.

### Setup

1. Open **Settings > Sync & Data > Cloud Sync & Backup**.
2. Tap **Sign in** with Google.
3. Both automatic sync toggles are enabled by default once signed in and can be adjusted independently:
    - **Sync custom songs after edits**: Syncs custom song edits across devices automatically.
    - **Sync settings automatically**: Backs up and syncs settings, playlists, favorites, and song preferences automatically after changes.
4. Tap **Sync with Google Drive now** anytime to reconcile both files immediately, or tap **Sync Data folder** to open your `Songbook/` folder in Google Drive.

### Safe Two-Way Merge (No Data Loss)

When syncing across multiple devices (including your very first sync on a device that already has local songs):

- Songbook fetches the latest cloud files first and **merges** them with local data rather than blindly overwriting.
- Songs created independently on different devices are combined into one unified library.
- If the same song was edited on two devices before syncing, **Last-Write-Wins** keeps the newest edit and preserves the other version inside the song's **version history** so nothing is lost.
- Deletions are tracked with tombstones so deleted songs stay deleted across devices.

### Managing Shared Resources

Under **Settings > Sync & Data > Shared resources**, you can review every song or playlist you have shared via Google Drive (with creation date, type, and title) and **revoke** public access at any time.

---

## Offline Backups & Local Folder Sync

Prefer keeping everything offline without a Google account? Songbook provides local options under **Settings > Sync & Data**:

- **Portable JSON backup**: Export `songbook-backup.json` containing all custom songs, playlists, favorites, and settings, or import a `.json` / `.bak` backup file to merge into your library.
- **Automatic local folder backup** (Android SAF / Linux): Pick a local folder (such as a Syncthing or Nextcloud synced directory) to keep automatic backups updated locally.
- **Bulk ZIP export/import**: In **My Songs**, select songs to export or import plain `"Artist - Title.txt"` files in a `.zip` archive.

---

## Android v1 Migration & Data Recovery

Upgrading from legacy **Songbook v1** on Android automatically migrates your custom songs, playlists, favorites, and transpositions on first launch while **leaving the original v1 files intact** on your device.

If you ever need to recover or re-import v1 data, open **Settings > Sync & Data > Songbook v1 Data Recovery** (shown automatically whenever v1 files or backups are detected):

- **Re-import from Songbook v1 (safe merge)**: Re-runs migration and merges any missing songs, playlists, or favorites without overwriting newer v2 edits.
- **Extract original v1 files (ZIP)**: Saves the untouched raw v1 JSON and backup files out of app storage as `songbook-v1-raw-files.zip`.
- **Restore from v1 daily backup**: Browse and restore any daily custom-song snapshot left by Songbook v1.
- **Import legacy v1 backup (`.bak`)**: Import a local `.bak` file manually, or restore a legacy `songbook-backup.bak` found in your Google Drive.
