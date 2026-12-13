#!/usr/bin/env python3
"""Sync built Flutter Web PWA bundle (flutter/build/web/) into songbook-api/static/app/."""

from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SRC = ROOT / "flutter" / "build" / "web"
DEFAULT_DST = ROOT.parent / "songbook-api" / "static" / "app"


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Copy flutter/build/web into songbook-api/static/app."
    )
    parser.add_argument("--src", type=Path, default=DEFAULT_SRC)
    parser.add_argument("--dst", type=Path, default=DEFAULT_DST)
    args = parser.parse_args()

    src = args.src.resolve()
    dst = args.dst.resolve()

    if not (src / "index.html").is_file():
        print(
            f"error: {src}/index.html not found. Run 'make fl-web-build' first.",
            file=sys.stderr,
        )
        return 1

    if not dst.parent.is_dir():
        print(
            f"error: target parent directory does not exist: {dst.parent}",
            file=sys.stderr,
        )
        return 1

    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(src, dst)

    count = sum(1 for p in dst.rglob("*") if p.is_file())
    print(f"Synced {count} PWA files from {src} -> {dst}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
