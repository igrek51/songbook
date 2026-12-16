#!/usr/bin/env python3
"""Sync built Flutter Web PWA bundle (flutter/build/web/) into songbook-api/static/app/."""

from __future__ import annotations

import argparse
import hashlib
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

    # Stamp a content-based build hash onto entrypoint JS references so CDN /
    # browser caches never serve stale main.dart.js after a deploy.
    main_js = dst / "main.dart.js"
    if main_js.is_file():
        build_hash = hashlib.sha256(main_js.read_bytes()).hexdigest()[:10]
        index_html = dst / "index.html"
        if index_html.is_file():
            html = index_html.read_text(encoding="utf-8")
            html = html.replace(
                'src="flutter_bootstrap.js"',
                f'src="flutter_bootstrap.js?v={build_hash}"',
            )
            html = html.replace(
                'href="favicon.png"',
                f'href="favicon.png?v={build_hash}"',
            )
            index_html.write_text(html, encoding="utf-8")

        bootstrap_js = dst / "flutter_bootstrap.js"
        if bootstrap_js.is_file():
            boot = bootstrap_js.read_text(encoding="utf-8")
            boot = boot.replace(
                '"mainJsPath":"main.dart.js"',
                f'"mainJsPath":"main.dart.js?v={build_hash}"',
            )
            bootstrap_js.write_text(boot, encoding="utf-8")
        print(f"Stamped PWA cache-bust version v={build_hash}")

    # Content-hash the tree-shaken MaterialIcons font filename in FontManifest.json
    # so CDN/browser caches can never serve an older icon subset missing new icons.
    icon_font = dst / "assets" / "fonts" / "MaterialIcons-Regular.otf"
    font_manifest = dst / "assets" / "FontManifest.json"
    if icon_font.is_file() and font_manifest.is_file():
        font_hash = hashlib.sha256(icon_font.read_bytes()).hexdigest()[:10]
        hashed_name = f"MaterialIcons-Regular.{font_hash}.otf"
        shutil.copy2(icon_font, icon_font.with_name(hashed_name))
        manifest_text = font_manifest.read_text(encoding="utf-8")
        updated_manifest = manifest_text.replace(
            "fonts/MaterialIcons-Regular.otf",
            f"fonts/{hashed_name}",
        )
        font_manifest.write_text(updated_manifest, encoding="utf-8")
        print(f"Hashed icon font -> fonts/{hashed_name}")

    count = sum(1 for p in dst.rglob("*") if p.is_file())
    print(f"Synced {count} PWA files from {src} -> {dst}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
