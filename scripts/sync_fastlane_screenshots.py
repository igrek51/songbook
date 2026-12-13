#!/usr/bin/env python3
"""Copy key mobile Web screenshots into Fastlane phoneScreenshots metadata."""

from __future__ import annotations

import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "flutter" / "build" / "screenshots"
DST = ROOT / "fastlane" / "metadata" / "android" / "en-US" / "images" / "phoneScreenshots"

MAPPING = [
    ("top_mobile.png", "01_top.png"),
    ("artists_mobile.png", "02_artists.png"),
    ("my_songs_mobile.png", "03_my_songs.png"),
    ("chord_diagrams_mobile.png", "04_chord_diagrams.png"),
    ("cast_mobile.png", "05_cast.png"),
    ("settings_mobile.png", "06_settings.png"),
]


def main() -> int:
    DST.mkdir(parents=True, exist_ok=True)
    for src_name, dst_name in MAPPING:
        src_file = SRC / src_name
        if not src_file.is_file():
            print(f"error: missing screenshot {src_file}", file=sys.stderr)
            return 1
        shutil.copy2(src_file, DST / dst_name)
    print(f"Copied {len(MAPPING)} Fastlane phone screenshots into {DST.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
