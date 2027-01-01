# Changelog - What's new in Songbook

All **user-facing**, notable changes will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.3.1] - 2027-01-01
### Changed
- **Store descriptions**: Clarified that the F-Droid build starts with an empty catalog and works offline once songs are added or downloaded from the default or a self-hosted server.

## [2.3.0] - 2027-01-01
### Added
- **Self-hosted server setting**: Configure a custom Songbook server (protocol and hostname) in Settings > Catalog.
- **Opt-in editor draft autosave**: Disabled by default; enable in Settings > Sync & Data to recover unsaved edits after the app closes in the background.
- **Non-UTF-8 import warnings**: Warns when imported text or ZIP song files contain invalid UTF-8 characters.

### Changed
- **FOSS / F-Droid builds**: Start with an empty local catalog (no bundled song lyrics) and startup catalog refresh disabled by default, with clear actions to load from a server or open My Songs.
- **Device-based privacy**: Removed persistent server-side accounts and stopped sending the device ID on app startup; deleting server data now resets the local device ID.

### Fixed
- **Local folder backup safety**: Prompts to restore & merge, overwrite, or cancel instead of replacing an existing backup when selecting a folder, and uses `.bak.json` mirror naming on Android.

## [2.2.2] - 2026-12-30
### Changed
- **Smaller Android APKs**: Enabled compressed native library packaging (`useLegacyPackaging`) and per-ABI split versioning for FOSS builds.

## [2.2.1] - 2026-12-30
### Fixed
- **SongCast room code input**: Automatically strips non-numeric characters (such as `#`) when entering a room code.
- **SongCast scroll sync**: Ensures exact top (`0%`) and bottom (`100%`) scroll alignment across devices with different font sizes and viewport heights.

## [2.2.0] - 2026-12-29
### Added
- **Google Drive startup sync**: Optional background sync on launch (enabled by default, runs at most once every 24 hours).
- **SongCast leave confirmation**: Confirm before leaving an active room.

### Changed
- **SongCast scroll sync**: Smooth percentage-based scroll following across devices with different screen sizes and font scaling.
- **Song preview font size**: Expanded range to `8`-`64` pt.

### Fixed
- **History**: Hidden unavailable song tombstones from the History list.

## [2.1.0] - 2026-12-28
### Added
- **Ordered song artists**: Songs now preserve an explicit primary and secondary artist order instead of always sorting alphabetically, with move controls in the Admin editor.

## [2.0.5] - 2026-12-28
### Added
- **AI Composer Edit mode & chat launchers**: Added an **Edit** tab for custom transformations on existing lyrics and chords (with 6 one-tap presets including **Fix Polish diacritics**, **Simplify chords**, and **Format for Songbook**), optional extra instructions in **Compose**, official Songbook Manual formatting links inside generated prompts, and direct **ChatGPT**, **Gemini**, and **Claude** buttons that copy the prompt and open a new chat.
- **Persistent Web app URLs**: Refreshing the browser on **Settings** (including category and highlight), **Chord Diagrams** (including the Detector tab), or **Song Preview** now restores the same view.
- **Store & docs refresh**: Updated Google Play 7-inch tablet, 10-inch tablet/desktop, and Android TV screenshots (EN & PL), added `{section:tab}` documentation to the Chord Format Guide, and replaced code snippets on Displaying Styles with real app screenshots.

### Changed
- **AI Composer availability & cleanup**: Enabled **AI Helper** for all Song Editor users (no longer admin-only) and switched strictly to prompt-based workflows by removing the BYOK Gemini API tab.
- **Polish tab label**: Shortened the bottom navigation / side rail tab from `"Moje Piosenki"` to `"Moje"` while keeping `"Moje Piosenki"` in the side drawer, AppBar title, and Settings home-screen picker.
- **Editor toolbar order**: Swapped **Duplicate** ahead of **Select Line** in the Song Editor toolbar.

### Fixed
- **iOS standalone PWA status bar & blur**: Switched `apple-mobile-web-app-status-bar-style` from `black-translucent` to `default` and scoped the opaque `#1564C0` top-edge anchor (`max(11px, env(safe-area-inset-top, 0px))`) strictly to iOS standalone mode.

## [2.0.4] - 2026-12-27
### Added
- **Update changelog snackbar**: Opening a newer version of Songbook for the first time shows a dismissible snackbar with a **Changelog** button (`Zmiany` in Polish). The last seen version is tracked per device.
- **Build revision & timestamp in Settings > About**: Shows the `git describe` revision and UTC build time below the version number (and copies the full version string on tap).
- **Backend API v2 in repository**: Added the self-hostable FastAPI + Django + SQLite server under `api/` with Docker Compose setup and `api/docs/API_V2.md`.

### Changed
- **Chord Detector UX**: Starts with all open strings on fretted instruments, keeps tap instructions visibly highlighted at all times, and simplifies the unmatched state header to `No matching chord`.
- **Polish terminology**: Updated `"Własne"` to `"Moje Piosenki"`, `"Diagramy chwytów"` to `"Diagramy akordów"`, `"Asystent AI"` to `"Kompozytor AI"`, `"Wykrywacz"` to `"Rozpoznaj"`, and unified `"chwyty"` to `"akordy"` across the Polish UI.
- **SongCast panel behavior**: Song Preview no longer automatically reopens the SongCast panel when opening a song.

### Removed
- Removed legacy Android Kotlin v1 code and Gradle build files from the repository.

### Fixed
- **iOS standalone PWA & landscape notch layout**: Fixed full-viewport sizing, removed duplicate bottom safe-area padding and the extra gap above the first song row, added a solid `#1564C0` top-edge status-bar anchor to counter iOS 26's blurred top gradient, and added horizontal safe-area insets for Song Preview's lyrics/spectator canvas, version switcher, and strumming bar in landscape.
- **Web PWA reload loop in Chrome**: Replaced Flutter 3.50's self-unregistering `flutter_service_worker.js` stub handling so `sw.js` no longer triggers repeated page reloads.
- **SongCast quiet reconnect**: Reconnects silently after backgrounding or locking the phone/browser instead of immediately surfacing network errors.
- **Capo visibility during live SongCast**: Capo controls now stay visible and editable in the Transpose panel during live SongCast sessions.

## [2.0.3] - 2026-12-23
### Added
- **Autoscroll countdown badge & upward overscroll**: Overscrolling up past the top edge while autoscroll is active starts or extends the initial wait timer (capped at the initial max duration) with the eye-focus indicator moving between top and middle. The Autoscroll toolbar icon shows the remaining seconds during the initial countdown.
- **Song Info hash & copyable fields**: Added a SHA-256 content hash, moved `ID` and `Hash` to the bottom of the dialog, and made `Title`, `Artist`, `ID`, `Hash`, and `Last updated` selectable.
- **Tap version to copy**: In **Settings > About**, the version item now reads `Songbook version <x.y.z>` and copies the version string to the clipboard when tapped.
- **Generic error details dialog**: Communication errors across SongCast, Settings, Admin, Account, and Shares now show a `"Communication breakdown: ..."` snackbar with a **DETAILS** action opening the full selectable error with clipboard copy.

### Changed
- **Unified My Songs context menu**: Custom songs on Playlists, Favorites, Search, and History now share the core My Songs context menu (`Manage playlists`, `Edit song`, `Share link`, `Song info`, `Version history`, `Propose to catalog`, `Delete`), keeping `Move to folder`, `Export as .txt`, `Copy as .txt`, and the trailing edit icon exclusively in My Songs.
- **Navigation tabs & drawer**: Added bottom navigation tabs (and wide rail) to **Artists**, **Latest**, and **Favorites**, and reordered the drawer Library section to `My Songs`, `Playlists`, `History`, `Favorites`, `My Proposals`.
- **Song Editor quick-fill & Reformat**: Quick-fill buttons now insert unique whole bracketed chord sections (e.g. `[Am F]`) instead of single chords. Clicking **Reformat** when lyrics are already formatted shows a `"Formatting is all good"` snackbar without focusing the text field.
- **Default Top bar shortcuts**: Disabled **Fullscreen** and **Random song** on the Song Preview toolbar by default (both stay in **More options** and can be re-enabled in Quick Settings or Settings).

### Removed
- Removed the floating loaded-preferences chip on Song Preview (saved transposition, capo, and per-song speed still restore silently).

### Fixed
- **SongCast explicit leave**: Leaving a SongCast room explicitly now clears the saved room so the lobby no longer offers to restore a closed session.
- **Side drawer highlight**: Fixed **Top** / **Playlists** remaining highlighted in the drawer while **Latest**, **Artists**, or **Favorites** is open.

## [2.0.2] - 2026-12-23
### Changed
- Hardened Google Drive sync atomicity and per-preference Last-Write-Wins merges.
- Improved v1 migration and daily backup CRDT merging and legacy ID remapping.

### Fixed
- Bounded share link decompression to prevent malformed-link crashes.
- Fixed SongCast queue navigation, leave/reconnect races, and narrow-viewport lyrics wrapping.
- Hardened Android tuner mic/audio threads, backup exclusions, and Linux OAuth handling.
- Added Admin song editor unsaved-changes guard and auth race fixes.

## [2.0.1] - 2026-12-22
### Added
- **Hide/Show toolbar** option in the Song Preview 3-dot menu.
- New Settings toggles: **Double-tap to start autoscroll** and **Keep editor version history**.
- Browser-aware **Install as a Web App** instructions dialog in **Settings > About** on Web.

### Changed
- Improved Android App Links handling for `/app/` and shared song/playlist links.
- Added per-preference Last-Write-Wins Google Drive sync and admin token sync.
- Tightened playlist detail top bar spacing so longer titles fit cleanly.

## [2.0.0] - 2026
### Added
- **Cross-platform Flutter v2 rewrite**: One unified offline-first app for **Web (PWA)**, **Android**, **iOS** (installable PWA), **Android TV**, and **Linux Desktop**, bundled with a community-created offline catalog.
- **Chromatic Tuner**: Real-time microphone pitch tracker across all 12 notes with automatic octave detection, continuous logarithmic-frequency scrolling plot (`-50¢` to `+50¢`) displaying chromatic note names while gliding between pitches, fully automatic adaptive noise-floor filtering (zero manual sensitivity presets), 0.5 s note-switch stability, and notation-aware note names.
- **Interactive Chord Diagrams & Detector**: Multi-voicing chord diagrams with tap-to-play acoustic guitar audio for **Guitar**, **Ukulele**, **Mandolin**, and **Piano**, an interactive reverse **Chord Detector** (reachable directly from Song Preview's chord diagrams panel), and Horizontal/Vertical diagram orientation toggle.
- **Per-Song Key, Capo & Autoscroll Preferences**: Remember transposition offset and Capo reminder (`Save preferred key for this song`) plus custom Autoscroll pace (`Save speed for this song`) per song.
- **SongCast (Live Jam) Overhaul**: Real-time WebSocket rooms with multiple presenters, automatic playlist attachment integrated into the Song Preview bottom playlist bar, animated **Slides mode** (1/2/4/8 lines) with centered line-snap guide and spectator **Show chords** toggle, one-tap sync back to the presented song, quick **Restore room** card, live room chat, and auto-dismissing join/leave/song notifications.
- **Cloud Sync & Backup (Google Drive)**: Split user-owned sync files (`Songbook/songbook-custom-songs.json` and `Songbook/songbook-settings.json`) with independent automatic sync toggles, safe two-way Last-Write-Wins merge with deletion tombstones and version history preservation, direct **Sync Data folder** shortcut, and **Shared resources** manager to inspect or revoke shared links.
- **Stateless Link Sharing & Ephemeral Previews**: Share custom songs and custom playlists via Google Drive short links (`/s2/...`) or self-contained links without storing private data on Songbook servers; shared songs open in a full-featured Song Preview (`Ephemeral` source) with one-tap **Save a personal copy**.
- **Fault-Tolerant Android v1 Migration & Recovery**: Automatic migration on upgrade leaving original v1 files intact, plus dedicated **Songbook v1 Data Recovery** tools (safe re-import, raw v1 ZIP extraction, daily backup restore, and legacy `.bak` Drive/file import).
- **File-Manager My Songs & Upgraded Song Editor**: Folder organization with synced sorting order, multi-select bulk ZIP export/delete, local version history, horizontally scrollable editor toolbar (`Reformat`, `Detect & Inline`, `+ Tab`, `[ ]`, `[`, cursor nudges, `Select line`, `Duplicate`, `Delete`, `Copy`, `Paste`) with desktop scroll arrows, collapsible desktop preview pane, bottom validation bar, and automatic chords-above format warning.
- **Playlists, Pinned Favorites & Smarter Random Song**: Dedicated Playlists tab with automatic pinned **Favorites**, toned playlist-count badge on Song Preview, unified vertical 3-dot menus, copyable Song Info fields (title, artist, song ID), and playlist-aware **Random song** picking.
- **Community Proposals & Anonymous Feedback**: Pre-submission proposal checks (formatting, chord presence, unchanged-song detection, duplicate prevention, chords-above warning), **My Proposals** & **Missing Song Requests**, and anonymous 2-way **Feedback** inbox with version/platform context.
- **Material 3 Themes & 100% FOSS Core**: *Dark Side of the Moon* (Dark, default), *Whiter Shade of Pale* (Light), System, and Pure Black (AMOLED) themes with segmented selectors, default inline chords, fullscreen notch/cutout safe padding, full English and Polish localization, and F-Droid compliant builds with zero ads, zero tracking, and zero Firebase/Crashlytics.

## [1.38.9] - 1922 - 2024-11-08
### Fixed
- Fixed launching dedicated Activity on Android TV devices.

## [1.38.8] - 1921 - 2024-11-07
### Added
- Command line allows to check and re-assign Unique Device ID.

### Changed
- Enhanced performance of real-time streaming the SongCast events, switched to WebSocket.

## [1.38.7] - 1920 - 2024-10-10
### Added
- Support for all song languages.

## [1.38.6] - 1919 - 2024-06-25
### Fixed
- Updated Google Play Billing flow.

## [1.38.5] - 1918 - 2024-05-27
### Added
- Added seventh chord diagrams for Ukulele (e.g. `C7`, `Am7`).
- Enable other lyrics languages, such as French.

### Fixed
- Fixed sharing the presenter's transposition key with Song Cast spectators.

## [1.38.4] - 1917 - 2024-04-15
### Changed
- Unique device ID is not included in the backup data,
  preventing from duplicating the same ID on many devices.

### Fixed
- Fixed `NotFoundException` for Drawable background_splash resource.

## [1.38.3] - 1916 - 2024-04-07
### Changed
- App icon has been recreated in a high resolution
  and made to fit the new Google Play Store requirements.

## [1.38.2] - 1915 - 2024-04-04
### Added
- SongCast can follow the transposition key set by the presenter.
  Spectators can turn this option in SongCast settings.

### Changed
- When in a playlist, song's context menu doesn't show an option to delete a song to prevent
  deleting it permanently by accident. There's only an option to remove it from the playlist.

### Fixed
- Fix: showing entire textfield in the song editor.

## [1.38.1] - 1914 - 2024-01-18
### Fixed
- Fix: already used item id on songs list.

## [1.38.0] - 1913 - 2024-01-18
### Added
- In the song's details, you can look up the hash to check whether two songs differ or not.
- You can turn on a new setting: "Keep custom songs in sync",
  which makes it to synchronize custom songs with online server whenever you read or modify a song.

### Changed
- Song Editor layout has been redesigned. All song's metadata can be edited in one view.
- "My Songs" are now called "Custom Songs".

### Fixed
- Fixed bug with a comment in line breaking displaying chords above the line.

## [1.37.3] - 1912 - 2023-11-24
### Changed
- User interfaces has been revamped. In particular, songs list got modernized layouts.
  Song is displayed in 2 lines layout, separating title from artist.

### Fixed
- Fullscreen mode is kept when a new song gets presented with SongCast.
- Delimiters inside compound chords are validated.
- Improved focusability when controlling app with keyboard arrows or D-pad.

## [1.36.4] - 1908 - 2023-10-20
### Changed
- Conflicts no longer happen in Custom songs synchronization
  due to using Conflict-free Replicated Data Type algorithm.

### Fixed
- Song Cast is now more stable in the rooms with many connected devices. 

## [1.36.3] - 1907 - 2023-10-08
### Fixed
- Fixed "File import canceled" on latest Android.
- Fixed lyrics still needing reformatting after doing Reformat.
- Improved reordering animation on playlists.

## [1.36.2] - 1906 - 2023-08-24
### Changed
- Shared song links are now using our songbook.igrek.dev domain 
  due to Firebase Dynamic Links shutdown. Old links may stop working soon.
- Added more context to errors. Enabled coroutine's stacktrace recovery.

### Fixed
- Fixed corrupted data error by saving backup file.
  This allows to recover if app has been terminated, while saving the data.
- Fix reordering animation on moveable items. Improved overscroll animation.

## [1.36.1] - 1905 - 2023-07-17
### Added
- "Swipe left" gesture on the song view to shuffle a random song again
  (if there's no open playlist).
- You can toggle songs of playlist (add or remove) on a "playlist fill" view.

### Fixed
- Fixed synchronization issue in editor session.
- Fixed updating playlists view after applying a change.

## [1.36.0] - 1904 - 2023-07-10
### Added
- You can join **Song Cast** room in a **web browser** to spectate the presented song.
  Copy the room link from the app, share it and open in a browser on a different device.
  It works best with **Slides mode** enabled on a presenter device.

### Fixed
- Optimized Jetpack Compose layouts.
- Optimized reordering list on a playlist view.
- Fixed 2 stability issues.

## [1.35.5] - 1903 - 2023-06-07
### Added
- Playlists can be reordered with a drag-and-drop icon.

### Fixed
- Fixed UI display error related to reordering songs on a playlist

## [1.35.4] - 1902 - 2023-05-31
### Fixed
- Fixed layout displaying issue.

## [1.35.3] - 1901 - 2023-05-29
### Added
- Added Support for **Song Cast** - displaying songs on many devices over Internet connection.
  You can create a room so that your friends could join it.
  Once the *Presenter* chooses a song,
  it will be broadcasted and displayed on all devices connected to a room.
  Share the code with others so they can join this room as *Spectators*.
  As a presenter you can control the song's scroll on all devices by either sharing scroll position or enabling **Slides mode**
  (click **Song Cast** icon in a song preview).
  **Slides mode** presents only selected lines of the song and animates them on Spectator's device.
- Some of the layouts started to use Jetpack Compose and Material Design Components.
- You can now transpose chords in the **Chords Editor**.
  Click *Transform* button, pick *Transpose chords* option and select the number of semitones.
- If unrecognized chords are found in a song,
  there is a warning displayed when opening a song.

### Changed
- Default chrods displaying style is now *Chords Above*.
- Minimal SDK version has been set to API 21 (Android 5.0 Lollipop).
- Bluetooth song sharing has been rejected in favour of Song Cast over Internet.
  Sharing over Internet is more reliable and does not require additional permissions.

## [1.34.5] - 1897 - 2023-04-13
### Added
- New commands for backing up and restoring app data by means of a dialog box.

### Changed
- *About* navigation item has been swapped with a *Manual* button.
- *Missing song* item is hidden in a navigation menu.
- App no longer asks for write permissions to access external storage.

### Fixed
- Optimize initialization and ad loading.
- Fixed initialization errors.
- Fix associating local songs with remote ones from a Sync Session.

## [1.34.4] - 1896 - 2023-03-27
### Fixed
- App tries to recover from fatal errors and better handles corrupted data.

## [1.34.3] - 1895 - 2023-03-27
### Changed
- When resetting user data, an additional backup file is being made.

### Fixed
- Fixed error involving corrupted data in case of finding an empty chord notation in the custom
  songs.
- Better error reports in case of insufficient permissions when reading a file.

## [1.34.2] - 1894 - 2023-03-21
### Added
- Songbook keeps daily backups of *My Songs*. 
  It saves versions of *My Songs* from last 14 days in a local directory `Internal Storage/Android/data/igrek.songbook/files/backup`.
  There's a new option in *Settings*: "Keep daily backups of My Songs", which is enabled by default.
- You can restore Your Songs by choosing "Restore My Songs from a local backup" in *Settings*.
  It gives you a chance to recover Your Songs from a local backup from last 14 days.
  This is particularly useful in case of corrupted data or when your songs are gone for other reasons.

### Changed
- In case of detecting corrupted user data, user can choose whether to exit or to reset local data.
- "Favourite songs" are now called "Liked Songs".

### Fixed
- Fixed corrupting user data in case of a concurrent loading. 

## [1.34.1] - 1893 - 2023-03-09
### Added
- Whenever Songbook app is updated, it prompts you to view the Changelog to see the latest changes.

## [1.34.0] - 1892 - 2023-03-09
### Added
- You can Synchronize your songs with a Web Editor to modify them in any browser, for instance on your desktop computer.
  Then synchronize them back to see the changes on your local device.
  Click 3-dots icon on *My Songs* and pick *Synchronize with Web Editor*.
  This will start a temporary session for 24 hours, which you can access by opening link on any device.
  If changes were made in both places (locally and remotely), there might be a conflict to be resolved.
- *Songbook Web UI* is available at [songbook.igrek.dev](https://songbook.igrek.dev/ui).
  Right now it only handles *Synchronize Sessions*.
- Changelog can be opened from the *About* window
  and is available at [Manual pages](https://igrek51.github.io/songbook/CHANGELOG/).
- Runtime logs from the application can be browsed in the app by typing the secret command `logs`.
- Copyright notices of the third-party libraries are linked in the *About* window.

### Fixed
- Overlapping chords in the "Chords Above" style are now displayed correctly.
- Lists of songs are now properly updated when a change to a custom song is applied.

## [1.33.2] - 1891 - 2023-01-19
### Added
- Non-fatal errors can be reported by clicking *Send Report* on an error pop-up.

### Changed
- Improved startup performance by loading user data asynchronously.

### Fixed
- Inverted chords (eg. `C/G`) are no longer splitted when wrapping the lines.
- Fixed security error on some devices when opening the external links, like Privacy Policy.

## [1.33.1] - 1890 - 2022-12-30
### Added
- Debug logs are included in reports in case of a crash.
