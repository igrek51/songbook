# Transpose & Capo

Transpose any song to match your vocal range or instrument tuning, and keep a personal Capo reminder per song.

[![Transpose panel](./assets/screenshots/transpose.png){ .sb-phone-shot }](./assets/screenshots/transpose.png)

## Using the Transpose Panel

Open the **Transpose** panel from the Song Preview toolbar (or the 3-dot menu). The panel docks at the bottom so you can read the chords as they change live.

- Tap **`-5`**, **`-1`**, **`+1`**, or **`+5`** to shift chords by semitones.
- Tap **`0`** at any time to reset transposition back to the original key.
- The current semitone offset is shown right above the buttons alongside the **Detected Key**.
- Tap anywhere on the song lyrics to dismiss the panel.

## Automatic Key Detection

Songbook analyzes the chords in a song and displays the detected musical key (for example `Detected Key: C` or `C / Am`). If a song has an official key recorded in catalog metadata, Songbook uses that key directly.

Key detection also chooses the right accidentals automatically (for example preferring `Bb` in F major instead of `A#`), unless **Force sharp notes** is enabled in **Settings > Chords**.

## Capo Reminder

Use the **`-`** / **`+`** Capo controls in the Transpose panel to record a capo fret (e.g., `Capo 5`).

- Setting a Capo displays a compact `Capo N` badge next to the song title in the header.
- Capo is a **visual reminder only** -- displayed chord shapes stay unchanged so you can transpose your chord shapes independently from where you clamp the capo.

## Saving Per-Song Preferences

Toggle **Save preferred key for this song** inside the Transpose panel to remember both your transposition offset and Capo position for that specific song. The next time you open it, Songbook restores your saved key and capo automatically.
