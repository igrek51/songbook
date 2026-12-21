# Chord Format Guide

Songbook uses a clean plain-text format compatible with **ChordPro**: UTF-8 text with chords placed **inline** in square brackets right before the syllable where the chord changes.

[![Chord Format Guide in Songbook](./assets/screenshots/chord-format-guide.png){ .sb-phone-shot }](./assets/screenshots/chord-format-guide.png)

## Core Rules

### 1. Place chords inline in `[square brackets]`

Put each chord directly before the word or syllable where the strum falls:

```text
Oh can't you [C]see, you belong to [G]me
How my poor heart [A]aches, with every step you [D]take
```

!!! failure "Avoid separate chord lines above lyrics"
    Do **not** align chords with spaces on a separate line above the lyrics:
    ```text
                 C                  G
    Oh can't you see, you belong to me
    ```
    Space-aligned lines break whenever text wraps, zooms, or uses a proportional font. Songbook can render inline `[brackets]` as **Chords above** automatically at display time (see [Displaying Styles](./displaying-styles.md)).

### 2. Mid-word chord changes

When a chord lands inside a word, place it at the syllable boundary:

```text
Halle[G]lujah, Halle[F]lujah
beau[Am]tiful
```

### 3. Skip section headers and repeat markers

Avoid labels like `[Verse]`, `[Chorus]`, `[Bridge]`, `[Intro]`, or `[x2]`. Square brackets are reserved for chords. If a chorus repeats, paste it again so musicians can autoscroll straight through without jumping back.

### 4. Rapid changes & optional chords

- Chain fast changes with dashes: `[Am-Em-Am]` or `[D Dsus2-D-Dsus4]`
- Mark optional passing chords in parentheses: `[C G (G7)]`

Songbook's chord diagram parser automatically splits dashes and parentheses into individual playable chords.

### 5. Use standard chord names

Combine a root note (`C`, `C#`, `Db`, ..., `B`) with a variant (`m`, `7`, `maj7`, `add9`, `sus4`, `dim`, `aug`, or empty for major):

- Valid: `C`, `G#`, `A7`, `F#maj7`, `Em`, `Bb`, `C#m`, `D/F#`
- Invalid: `Fm#` (write `F#m` instead)

For public catalog proposals, **English notation** (`Am`, `B`, `Bb`, `F#m`) is recommended.

### 6. Personal comments

Wrap personal notes in curly braces `{...}`:

```text
{slow intro}
{fingerpicking}
```

## Converting "Chords Above Lyrics" Tabs

If you paste a song copied from a tab website where chords sit on separate lines above the lyrics, tap **Detect & Inline** in the [Song Editor](./chords-editor.md) to merge them automatically into inline `[brackets]`, then run **Validate** to verify syntax.

## File Format & Imports

- **Encoding**: UTF-8
- **Extensions**: `.txt` or `.cho` (plus `.pdf` text extraction and `.zip` bulk archives)
- **Compatibility**: Subset of standard **ChordPro**.
