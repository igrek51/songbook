# Chromatic Tuner

Tune your guitar, ukulele, mandolin, violin, or any acoustic/electric instrument right inside Songbook using your device microphone.

[![Chromatic Tuner](./assets/screenshots/tuner.png){ .sb-phone-shot }](./assets/screenshots/tuner.png)

## How to Use It

1. Open **Chromatic Tuner** from the side drawer under **Tools**.
2. Grant microphone access when prompted (audio is processed **100% locally** on your device and never leaves it).
3. Pluck a single string or play a sustained note.

## Reading the Display

- **Note & Octave**: Automatically detects all 12 chromatic notes and octave numbers (for example `A4` at `440.0 Hz`, or `E2`, `A2`, `D3`, `G3`, `B3`, `E4` for standard guitar tuning).
- **Notation-aware**: Respects your active [Chord Notation](./chord-notations.md) setting (for example showing `H` instead of `B` when German notation is selected).
- **Real-time Pitch Graph**: The moving horizontal plot tracks pitch deviation over time from **`-50¢`** (flat) to **`+50¢`** (sharp), with a highlighted green in-tune band around `0¢`.
- **Guidance**: Displays exact frequency in Hz, target pitch frequency, cent offset, and whether to tighten (`Too low`) or loosen (`Too high`) the string.

!!! tip "Works for alternate tunings too"
    Because the tuner is fully chromatic and auto-detects every pitch across all 12 notes, it works effortlessly for Drop D, DADGAD, half-step down, ukulele, mandolin, and bass tunings without manual string locking.
