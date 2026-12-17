# Displaying Styles
Songbook allows to customize the style of displaying chords in a song.

Thanks to indicating precisely the place where the chord is accentuated (right before the word),
Songbook can interpret that information in different ways when displaying a chord.
You can choose how you want to display the chords in settings.

Given the following text file
```
Oh can't you [C]see, you belong to [G]me
How my poor heart [A]aches, with every step you [D]take
```

you can choose how to present the chords on a song preview:

- **Chords inline (among the words)** (as original text, but chords are bold with a color accent)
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

- **Chords aligned to right (at the end of line)**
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

!!! info "Remember"
    When editing a song, don't put the chords above words, keep them in the same line (among the words).
    Don't choose for others.
    Let others pick their favourite displaying style.
