#!/usr/bin/env python3
"""Capture headless Chrome screenshots of the built Flutter Web app (/app/).

Zero external Python dependencies (uses stdlib http.server + headless Chrome).
Outputs PNGs into flutter/build/screenshots/.
"""

from __future__ import annotations

import argparse
import functools
import http.server
import os
import shutil
import socketserver
import subprocess
import sys
import threading
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WEB_BUILD_DIR = ROOT / "flutter" / "build" / "web"
DEFAULT_OUT_DIR = ROOT / "flutter" / "build" / "screenshots"

VIEWPORTS = {
    "mobile": (390, 844),
    "desktop": (1280, 800),
}

DEFAULT_ROUTES = [
    ("top", "/app/#/top"),
    ("search", "/app/#/search"),
    ("artists", "/app/#/artists"),
    ("latest", "/app/#/latest"),
    ("settings", "/app/#/settings"),
]


class AppBaseHandler(http.server.SimpleHTTPRequestHandler):
    """Serve flutter/build/web under /app/ with SPA fallback."""

    def translate_path(self, path: str) -> str:
        clean = path.split("?", 1)[0].split("#", 1)[0]
        if clean == "/app":
            clean = "/app/"
        if clean.startswith("/app/"):
            rel = clean[len("/app/") :]
        else:
            rel = clean.lstrip("/")
        candidate = (WEB_BUILD_DIR / rel).resolve()
        if candidate.is_file() and str(candidate).startswith(str(WEB_BUILD_DIR.resolve())):
            return str(candidate)
        return str(WEB_BUILD_DIR / "index.html")

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        pass


def find_chrome() -> str:
    for candidate in (
        os.environ.get("CHROME_BIN"),
        "google-chrome",
        "chromium",
        "chromium-browser",
    ):
        if candidate:
            found = shutil.which(candidate)
            if found:
                return found
    raise RuntimeError(
        "Chrome/Chromium binary not found. Install google-chrome or set CHROME_BIN."
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Capture Flutter Web screenshots.")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT_DIR)
    parser.add_argument("--budget-ms", type=int, default=6000)
    args = parser.parse_args()

    if not (WEB_BUILD_DIR / "index.html").is_file():
        print(
            f"Web build not found at {WEB_BUILD_DIR}. Run 'make fl-web-build' first.",
            file=sys.stderr,
        )
        return 1

    chrome = find_chrome()
    args.out.mkdir(parents=True, exist_ok=True)

    handler = functools.partial(AppBaseHandler, directory=str(WEB_BUILD_DIR))
    with socketserver.TCPServer(("127.0.0.1", 0), handler) as httpd:
        port = httpd.server_address[1]
        thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        thread.start()

        try:
            for viewport_name, (width, height) in VIEWPORTS.items():
                for route_name, route_path in DEFAULT_ROUTES:
                    url = f"http://127.0.0.1:{port}{route_path}"
                    out_file = args.out / f"{route_name}_{viewport_name}.png"
                    cmd = [
                        chrome,
                        "--headless=new",
                        "--disable-gpu",
                        "--no-sandbox",
                        "--hide-scrollbars",
                        f"--window-size={width},{height}",
                        f"--virtual-time-budget={args.budget_ms}",
                        f"--screenshot={out_file}",
                        url,
                    ]
                    subprocess.run(
                        cmd,
                        check=True,
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                    )
                    if not out_file.is_file() or out_file.stat().st_size == 0:
                        raise RuntimeError(f"Failed to capture {out_file}")
                    print(f"Captured {out_file.relative_to(ROOT)} ({out_file.stat().st_size} bytes)")
        finally:
            httpd.shutdown()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
