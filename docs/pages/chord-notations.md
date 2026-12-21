# Chord Notations

**Chord Notation** controls how note names and minor chords are written across Song Preview, Transpose, Chord Diagrams, and the Chromatic Tuner.

Change your preferred notation anytime in **Quick Settings** or **Settings > Chords > Chord notation**.

## Supported Notations

| Notation | Common regions | Minor style | 12 chromatic notes |
|---|---|---|---|
| **English (B, F#)** | Global default | `Em`, `Am` | `A`, `A#`/`Bb`, `B`, `C`, `C#`/`Db`, `D`, `D#`/`Eb`, `E`, `F`, `F#`/`Gb`, `G`, `G#`/`Ab` |
| **German (H, F#)** | Poland, Germany, Austria, Czechia, Nordics, Central Europe | lowercase (`e`, `a`) | `A`, `A#`/`B`, `H`, `C`, `C#`/`Db`, `D`, `D#`/`Eb`, `E`, `F`, `F#`/`Gb`, `G`, `G#`/`Ab` |
| **German (H, Fis)** | German-speaking & Central Europe (`-is`/`-es` style) | lowercase (`e`, `a`) | `A`, `Ais`/`B`, `H`, `C`, `Cis`/`Des`, `D`, `Dis`/`Es`, `E`, `F`, `Fis`/`Ges`, `G`, `Gis`/`As` |
| **Dutch (B, Fis)** | Netherlands, Indonesia | `Em`, `Am` | `A`, `Ais`/`Bes`, `B`, `C`, `Cis`/`Des`, `D`, `Dis`/`Es`, `E`, `F`, `Fis`/`Ges`, `G`, `Gis`/`As` |
| **Solfege (Do-Re)** | Italy, France, Spain, Romania, Latin America, Greece | `Mim`, `Lam` | `La`, `La#`/`Sib`, `Si`, `Do`, `Do#`/`Reb`, `Re`, `Re#`/`Mib`, `Mi`, `Fa`, `Fa#`/`Solb`, `Sol`, `Sol#`/`Lab` |
| **Japanese** | Japan | `Im`, `Nim` | `I`, `Ei-i`/`Hen-ro`, `Ro`, `Ha`, `Ei-ha`/`Hen-ni`, `Ni`, `Ei-ni`/`Hen-ho`, `Ho`, `He`, `Ei-he`/`Hen-to`, `To`, `Ei-to`/`Hen-i` |

!!! warning "English `B` vs German `B` / `H`"
    In **English** notation, `B` is one semitone below `C` (`Bb` is two semitones below `C`).
    In **German** notation, `H` is one semitone below `C`, while `B` is two semitones below `C` (equivalent to English `Bb`), and minor chords use lowercase letters (`e` = `Em`).
    Make sure your song's source notation matches what you enter in the editor so transposition converts accurately.

## Sharps (`#`) vs Flats (`b`)

By default, Songbook selects sharps or flats automatically based on the song's detected key (for example, `Bb` in F major rather than `A#`, so each scale letter appears once).

If you prefer always seeing sharp note names (`F#`, `C#`, `A#`) regardless of key, enable **Force sharp notes** in **Settings > Chords**.
