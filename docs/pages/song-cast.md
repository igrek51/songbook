# SongCast (Live Jam)

Play together with friends in real time. **SongCast** broadcasts the active song, transposition, playlist, and scroll position from one or more **Presenters** to any number of **Spectators** over WebSockets across phones, tablets, browsers, and desktop.

[![SongCast](./assets/screenshots/song-cast.png){ .sb-phone-shot }](./assets/screenshots/song-cast.png)

## Starting or Restoring a Room (Presenter)

1. Open **SongCast** from the side drawer (under **Tools**) or the desktop rail.
2. If you recently left a room, a prominent **Restore room** card appears at the top so you can rejoin with one tap.
3. Set your display name (or tap the reset icon to roll a random *Adjective Animal* name).
4. Tap **Start a SongCast room** to create a 6-digit room code and use **Copy link** to copy the invite link (`https://songbook.igrek.dev/c/<code>`).
5. Open any song or playlist. Opening a song from a playlist automatically attaches that playlist to the SongCast room and shows the standard bottom playlist navigation bar. If nothing is currently playing in the Lobby, you can also tap **Open last song** to present your most recently opened song immediately, or clear the active song / playlist from the Lobby anytime.

## Joining a Room & Multiple Presenters

1. Open **SongCast** and enter the 6-digit room code, or open the room link directly. Joining lands you in the **Lobby** so you can see who is in the room, read room chat, and jump into the song when ready.
2. Spectators keep their own preferred **font size**, **chord display style**, **chord notation**, and **instrument diagrams**, and can toggle whether to follow the presenter's transposition key or scroll.
3. Spectators can also browse other songs freely and tap the sync button anytime to jump right back to the currently presented song.
4. **Multiple presenters**: A presenter can promote other room members to presenter without giving up their own presenter role.
5. **Live notifications & chat**: Auto-dismissing notifications appear when someone joins, leaves, presents a new song, or sends a chat message (with an `OPEN` shortcut to the Lobby).

## Presenter & Spectator Controls on Song Preview

When a SongCast session is active, the **SongCast** icon in the Song Preview toolbar glows to show you are live, and opens the docked **SongCast** bar (which stacks cleanly with the bottom Playlist bar):

- **Lobby shortcut**: Jump straight back to the SongCast Lobby from the docked bar.
- **Scroll sync**: Broadcast live scroll position across all connected devices.
- **Slides mode (`1 line`, `2 lines`, `4 lines`, `8 lines`)**: On the presenter's screen, a centered focus area snaps to lyric lines with an alignment guide so you can see lines before and after; on spectators' screens, advancing forward or backward animates lines smoothly into place.
- **Spectator view options**: Switch between **Full lyrics** and **Slide view**, and toggle **Show chords** right from the bottom SongCast bar.
