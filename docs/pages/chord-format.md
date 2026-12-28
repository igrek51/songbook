# Chord Format Guide

Songbook uses a clean plain-text format compatible with **ChordPro**: UTF-8 text with chords placed **inline** in square brackets right before the word or syllable where the chord changes.

[![Chord Format Guide in Songbook](./assets/screenshots/chord-format-guide.png){ .sb-phone-shot }](./assets/screenshots/chord-format-guide.png)

## Core Rules

### 1. Place chords inline in `[square brackets]`

Put each chord directly before the word or accented syllable where the change falls:

```text
Oh can't you [C]see, you belong to [G]me
How my poor heart [A]aches, with every step you [D]take
```

Attach each chord to the **following** word, never glued to the end of the previous word:

- Good: `never [G]gonna`
- Avoid: `never[G] gonna`

!!! failure "Avoid separate chord lines above lyrics"
    Do **not** align chords with spaces on a separate line above the lyrics:
    ```text
                 C                  G
    Oh can't you see, you belong to me
    ```
    Space-aligned lines drift whenever text wraps, zooms, or uses a proportional font. Songbook can render inline `[brackets]` as **Chords above** automatically at display time (see [Displaying Styles](./displaying-styles.md)).

### 2. Mid-word chord changes

When a chord lands inside a word, place it at a natural syllable boundary:

```text
Halle[G]lujah, Halle[F]lujah
beau[Am]tiful
```

### 3. Skip section headers and repeat markers

Avoid labels like `[Verse]`, `[Chorus]`, `[Bridge]`, `[Intro]`, `[Outro]`, `[Solo]`, or `[x2]`. Square brackets are reserved for chords. If a chorus repeats, paste it out in full with its chords so musicians can autoscroll straight through without jumping back.

### 4. Rapid changes, progressions & optional chords

- Group intro, instrumental, or end-of-line progressions inside one bracket block: `[Em C G D]`
- Chain fast changes with dashes: `[Am-Em-Am]` or `[D Dsus2-D-Dsus4]`
- Mark optional passing chords in parentheses: `[C G (G7)]`

Songbook's chord diagram parser automatically splits spaces, dashes, and parentheses into individual playable chords.

### 5. Use standard chord names

Combine a root note (`C`, `C#`, `Db`, ..., `B`) with a variant (`m`, `7`, `maj7`, `add9`, `sus4`, `dim`, `aug`, or empty for major):

- Valid: `C`, `G#`, `A7`, `F#maj7`, `Em`, `Bb`, `C#m`, `D/F#`
- Invalid: `Fm#` (write `F#m` instead)

Keep one consistent musical key and chord notation across the whole song (see [Chord Notations](./chord-notations.md)). For public catalog proposals, **English notation** (`Am`, `B`, `Bb`, `F#m`) is recommended.

### 6. Personal comments

Wrap performance notes or comments in curly braces `{...}`:

```text
{slow intro}
{fingerpicking}
```

### 7. Guitar tab sections (`{section:tab}`)

Wrap ASCII tablature blocks in `{section:tab}` and `{/section}`:

```text
{section:tab}
e|------0-----0---|
B|----1-----1-----|
G|--0-----0-------|
D|----------------|
A|3---------------|
E|----------------|
{/section}
```

How Songbook handles tab blocks:

- **Monospace, no wrapping**: tab lines stay aligned in a monospace font and scroll horizontally on narrow screens instead of wrapping.
- **Safe during formatting and transposition**: **Reformat** and **Transpose** leave tab blocks untouched so fret numbers never shift or lose spacing.
- **Header-safe**: `{section:tab}` is preserved as song content even if it appears at the top of a `.txt` or `.cho` file (it is not parsed as a metadata directive).
- **One-tap insert**: tap **`+ Tab`** in the [Song Editor](./chords-editor.md) toolbar to insert an empty 6-string tab template at the cursor.
- **ChordPro aliases**: Songbook also accepts `{start_of_tab}` / `{sot}` to open and `{end_of_tab}` / `{eot}` to close (tags are case-insensitive).

Separate tab blocks from surrounding verses with a blank line for readability.

## Converting "Chords Above Lyrics" Tabs

If you paste a song copied from a tab website where chords sit on separate lines above the lyrics:

1. Tap **Detect & Inline** in the [Song Editor](./chords-editor.md) toolbar to merge chord lines into inline `[brackets]`.
2. Tap **Reformat** to clean redundant spaces and normalize bracket spacing.
3. Check the validation banner at the bottom of the editor for unclosed brackets or unrecognized chords.

For trickier drafts or songs you want to compose or clean up with ChatGPT, Gemini, or Claude, tap **AI Composer** in the editor toolbar (uses the **Compose** and **Edit** prompt tabs).

## File Format & Imports

- **Encoding**: UTF-8
- **Extensions**: `.txt` or `.cho` (plus `.pdf` text extraction and `.zip` bulk archives)
- **Compatibility**: Subset of standard **ChordPro**.
