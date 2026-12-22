#!/usr/bin/env python3
"""Sync freshly captured Flutter v2 screenshots into docs/pages/assets/screenshots/."""

from __future__ import annotations

import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = ROOT / "flutter" / "build" / "screenshots"
DST_DIR = ROOT / "docs" / "pages" / "assets" / "screenshots"
FAVICON_SRC = ROOT / "flutter" / "web" / "favicon.png"
FAVICON_DST = ROOT / "docs" / "pages" / "assets" / "favicon.png"

MAPPING = {
    "song_preview_mobile.png": "song-preview.png",
    "song_preview_desktop.png": "song-preview-desktop.png",
    "top_mobile.png": "top-songs.png",
    "search_mobile.png": "search.png",
    "transpose_mobile.png": "transpose.png",
    "autoscroll_mobile.png": "autoscroll.png",
    "quick_settings_mobile.png": "quick-settings.png",
    "chord_diagrams_mobile.png": "chord-diagrams.png",
    "chord_diagrams_desktop.png": "chord-diagrams-desktop.png",
    "chord_detector_mobile.png": "chord-detector.png",
    "tuner_mobile.png": "tuner.png",
    "cast_mobile.png": "song-cast.png",
    "editor_mobile.png": "editor.png",
    "tutorial_mobile.png": "chord-format-guide.png",
    "my_songs_mobile.png": "my-songs.png",
    "playlists_mobile.png": "playlists.png",
    "settings_desktop.png": "settings-desktop.png",
}


def main() -> int:
    DST_DIR.mkdir(parents=True, exist_ok=True)
    missing = [src for src in MAPPING if not (SRC_DIR / src).is_file()]
    if missing:
        print(f"Missing screenshots in {SRC_DIR}: {', '.join(missing)}", file=sys.stderr)
        return 1
    for src_name, dst_name in MAPPING.items():
        shutil.copy2(SRC_DIR / src_name, DST_DIR / dst_name)
    if FAVICON_SRC.is_file():
        shutil.copy2(FAVICON_SRC, FAVICON_DST)
    print(f"Synced {len(MAPPING)} screenshots to {DST_DIR.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
