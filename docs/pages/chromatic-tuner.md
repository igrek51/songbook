# Chromatic Tuner

Tune your guitar, ukulele, mandolin, violin, bass, or any acoustic/electric instrument right inside Songbook using your device microphone.

[![Chromatic Tuner](./assets/screenshots/tuner.png){ .sb-phone-shot }](./assets/screenshots/tuner.png)

## How to Use It

1. Open **Chromatic Tuner** from the side drawer under **Tools** (or from the desktop navigation rail).
2. Grant microphone access when prompted (audio is processed **100% locally** on your device and never leaves it).
3. Pluck a single string or play a sustained note. On mobile, microphone capture automatically pauses when you switch apps and resumes when you return.

## Reading the Display

- **Note & Octave**: Automatically detects all 12 chromatic notes and octave numbers (for example `A4` at `440.0 Hz`, or `E2`, `A2`, `D3`, `G3`, `B3`, `E4` for standard guitar tuning).
- **Notation-aware**: Respects your active [Chord Notation](./chord-notations.md) setting (for example showing `H` instead of `B` when German notation is selected).
- **Continuous Logarithmic Pitch Graph**: The live scrolling plot displays a continuous logarithmic frequency Y-axis spanning **`-50¢`** (flat) to **`+50¢`** (sharp) around a green perfect-pitch line. When your pitch moves to another note, the graph smoothly scrolls up or down across chromatic notes and labels each note along the Y-axis as it glides into place.
- **Smart Stability & Adaptive Noise Gate**: An automatic adaptive noise floor adjusts to quiet or noisy rooms without manual sensitivity settings, filtering out background chatter and 50/60 Hz mains hum, while a 0.5-second stability window prevents the active note from jumping on brief pick transients or overtones.
- **Guidance**: Displays exact frequency in Hz, target pitch frequency, cent offset, input loudness meter, and whether to tighten (`Too low`) or loosen (`Too high`) the string.

!!! tip "Works for alternate tunings too"
    Because the tuner is fully chromatic and auto-detects every pitch across all 12 notes, it works effortlessly for Drop D, DADGAD, half-step down, ukulele, mandolin, and bass tunings without manual string locking.
