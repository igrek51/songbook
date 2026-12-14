#!/usr/bin/env python3
"""Generate Android legacy mipmap PNG icons from flutter/web/icons/Icon-512.png."""

from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "flutter" / "web" / "icons" / "Icon-512.png"
RES = ROOT / "flutter" / "android" / "app" / "src" / "main" / "res"

SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}


def resize_with_pil(src: Path, dst: Path, size: int) -> bool:
    try:
        from PIL import Image  # type: ignore[import-not-found]
    except ImportError:
        return False
    with Image.open(src) as img:
        resized = img.convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
        resized.save(dst, format="PNG", optimize=True)
    return True


def resize_with_convert(src: Path, dst: Path, size: int) -> bool:
    tool = shutil.which("magick") or shutil.which("convert")
    if not tool:
        return False
    subprocess.run(
        [tool, str(src), "-resize", f"{size}x{size}", str(dst)],
        check=True,
    )
    return True


def main() -> int:
    if not SRC.is_file():
        print(f"error: source icon missing: {SRC}", file=sys.stderr)
        return 1

    for folder, size in SIZES.items():
        dst = RES / folder / "ic_launcher.png"
        dst.parent.mkdir(parents=True, exist_ok=True)
        if not (resize_with_pil(SRC, dst, size) or resize_with_convert(SRC, dst, size)):
            # Fallback: copy 192px icon as-is if neither PIL nor ImageMagick is available.
            shutil.copy2(ROOT / "flutter" / "web" / "icons" / "Icon-192.png", dst)
        print(f"Generated {dst.relative_to(ROOT)} ({size}x{size})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
