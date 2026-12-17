# Chord Format Specification

*Songbook* uses a simple text file format to represent songs.
It is **compatible with the widely-used Chord Pro format** --
any `.txt` file with chords in `[brackets]` placed inline with lyrics will work.

The chords are placed between square brackets `[` and `]`, e.g. `[C7]`.
Only chords get brackets; everything else is plain lyrics.

## Formatting Rules

### 1. Mark chords with square brackets

```
Oh can't you [C]see, you belong to [G]me
```

### 2. Place chords inline with lyrics, right before the word (or syllable) they accent

```
Oh can't you [C]see, you belong to [G]me
How my poor heart [A]aches, with every step you [D]take
```

The chord goes **immediately before** the word where the strum or accent falls.
This is the only rule that matters. Everything else follows from it.

!!! failure "Don't"
    **Do not place chords on a separate line above the lyrics.**

If you have a source that looks like this:

```
             C                  G
Oh can't you see, you belong to me
                  A                         D
How my poor heart aches, with every step you take
```

you must **merge** the chords into the lyrics at their column positions:

```
Oh can't you [C]see, you belong to [G]me
How my poor heart [A]aches, with every step you [D]take
```

Songbook can render chords above the lyrics at display time -
see [Displaying Styles](./displaying-styles.md). But the source file must
keep them inline to preserve exact positioning regardless of font styles or word wrapping.

### 3. Chord changes inside a word - split at syllable boundaries

For precise accent placement, a chord can fall **mid-word**.
Insert the chord at the syllable boundary nearest the column position:

Source (chords above text):
```
    Am
beautiful
```
Result: `beau[Am]tiful`

Source (chords above text):
```
     G           F
Hallelujah, Hallelujah
```
Result: `Halle[G]lujah, Halle[F]lujah`

This is essential for songs with complex rhythms or when importing from
tab sites that use the line-above format.

### 4. No section headers, no annotations

!!! failure "Don't"
    Do **not** include labels like `[Verse]`, `[Chorus]`, `[Bridge]`,
    `[Solo]`, `[Intro]`, `[Outro]`, `[Instrumental]`, `[Refrain]`, `[x2]`.
    Include only lyrics with chords.

If a section repeats, **copy-paste it** instead of referring back.
This keeps the file scrollable without jumping around.

### 5. End-of-line chords (simple songs)

For very simple strumming patterns, chords may be grouped at the **end of the line**
(though it's encouraged to place them inline before the word they accent):

```
Smoke on the water [C G#]
```

### 6. Quick chord changes

Use a dash to chain fast changes: `D Dsus2-D-Dsus4`
Mark optional chords with parentheses: `[C G (G7)]`

### 7. Use the right notation

Use **English notation** (`Am`, `C#`, `F#m`) for broad compatibility.
See [Chord Notations](./chord-notations.md) for details.

### 8. Reformat and Validate before publishing

Use the built-in [Reformat and Validate tools](./chords-editor.md#tools)
to clean up spacing and catch invalid chords.

## Converting from "chords above lyrics" (Ultimate Guitar etc.)

If you have a tab written as two rows:

```
             C                  G
Oh can't you see, you belong to me
                  A                         D
How my poor heart aches, with every step you take
```

Take each chord from the upper line and insert it **at its column position**
into the text line below. If a chord lands in the middle of a word, split
that word at the closest syllable boundary:

```
Oh can't you [C]see, you belong to [G]me
How my poor heart [A]aches, with every step you [D]take
```

(`C` aligns with the `s` in "see", `G` with the `m` in "me", `A` with the `a` in "aches",
and `D` with the `t` in "take" -- each placed right before the word.)

## Valid chords

A chord name has two parts:

- **Main note** -- `C`, `C#`, `Db`, `D`, `D#`, `Eb`, `E`, `F`, `F#`, `Gb`, `G`, `G#`, `Ab`, `A`, `A#`, `Bb`, `B`
- **Variant** -- `m`, `7`, `maj7`, `add9`, `sus4`, `dim`, `aug`, etc., or empty (major)

Valid examples: `C`, `G#`, `A7`, `F#maj7`, `Em`, `Bb`, `C#m`

!!! failure "Don't"
    `Fm#` is wrong. Write `F#m` instead (F sharp minor).

## Example

```
Oh can't you [C]see, you belong to [G]me
How my poor heart [A]aches, with every step you [D]take
```

## Comments

Place comments in curly braces for personal notes:

```
{capo on 2 fret}
{original key: Dm}
{x2}
```

Avoid publishing songs with comments.

Find out more about the [**Chords Editor**](./chords-editor.md), which has a lot of useful tools for editing and transforming songs.

## Importing songs

To load a song into **My songs**, you can import it from a **local file**
or any **cloud drive** supported by your device (like Google Drive).

Supported formats:

- **Text file** (`.txt`) -- native Songbook / Chord Pro format
- **PDF document** (`.pdf`) -- raw text will be extracted
- **Google Docs** document

!!! note
    When importing a **PDF** file, the raw text will be extracted.
    The extracted text may differ from the original PDF layout,
    especially if it contains tables or complex paragraph formatting.

## File format

- **Encoding**: UTF-8
- **Extension**: `.txt` (or any, but `.txt` is conventional)
- **Compatibility**: This format is a subset of **Chord Pro**, so files can be
  used with other Chord Pro-compatible tools and songbooks.

## Displaying style benefits

Because chords are tied to exact positions in the text, Songbook can
render them in multiple visual styles at display time.

Given the following source file:

```
Oh can't you [C]see, you belong to [G]me
How my poor heart [A]aches, with every step you [D]take
```

You can choose how to present the chords:

- **Chords inline (among the words)** -- chords are bold with a color accent
    ```
    Oh can't you C see, you belong to G me
    How my poor heart A aches, with every step you D take
    ```

- **Chords above the lyrics (on a separate line)**
    ```
                 C                  G
    Oh can't you see, you belong to me
                      A                         D
    How my poor heart aches, with every step you take
    ```

- **Chords aligned to the right (at the end of line)**
    ```
    Oh can't you see, you belong to me                       C G
    How my poor heart aches, with every step you take        A D
    ```

- **Lyrics alone (chords hidden)**
    ```
    Oh can't you see, you belong to me
    How my poor heart aches, with every step you take
    ```

- **Chords alone (lyrics hidden)**
    ```
    C G
    A D
    ```

See [Displaying Styles](./displaying-styles.md) for more details.

!!! info "Remember"
    Always keep chords inline (in the same line among the words) in the source file.
    Don't choose for others.
    Let listeners choose their favourite display style.
