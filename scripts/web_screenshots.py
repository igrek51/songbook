#!/usr/bin/env python3
"""Capture headless Chrome screenshots of the built Flutter Web app (/app/).

Zero external Python dependencies (uses stdlib http.server + minimal CDP
WebSocket client). Outputs PNGs into flutter/build/screenshots/.
"""

from __future__ import annotations

import argparse
import base64
import functools
import http.server
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path
from typing import Any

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
    ("my_songs", "/app/#/custom-songs"),
    ("editor", "/app/#/editor/new"),
    ("tutorial", "/app/#/editor-tutorial"),
    ("cast", "/app/#/cast"),
    ("chord_diagrams", "/app/#/chord-diagrams"),
    ("feedback", "/app/#/feedback"),
    ("settings", "/app/#/settings"),
    ("admin", "/app/#/admin"),
]


class AppBaseHandler(http.server.SimpleHTTPRequestHandler):
    """Serve flutter/build/web under /app/ with SPA fallback and WASM MIME."""

    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".js": "application/javascript",
    }

    def translate_path(self, path: str) -> str:
        clean = path.split("?", 1)[0].split("#", 1)[0]
        if clean == "/app":
            clean = "/app/"
        if clean.startswith("/app/"):
            rel = clean[len("/app/") :]
        else:
            rel = clean.lstrip("/")
        candidate = (WEB_BUILD_DIR / rel).resolve()
        if candidate.is_file() and str(candidate).startswith(
            str(WEB_BUILD_DIR.resolve())
        ):
            return str(candidate)
        return str(WEB_BUILD_DIR / "index.html")

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        if os.environ.get("VERBOSE_SCREENSHOTS"):
            super().log_message(format, *args)


class MinimalCdpClient:
    """Minimal RFC 6455 WebSocket client for Chrome DevTools Protocol."""

    def __init__(self, ws_url: str) -> None:
        assert ws_url.startswith("ws://")
        host_port, path = ws_url[5:].split("/", 1)
        host, port_str = host_port.split(":", 1)
        self._sock = socket.create_connection((host, int(port_str)), timeout=30)
        self._buf = bytearray()
        self._next_id = 1

        key = base64.b64encode(os.urandom(16)).decode("ascii")
        handshake = (
            f"GET /{path} HTTP/1.1\r\n"
            f"Host: {host_port}\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n\r\n"
        )
        self._sock.sendall(handshake.encode("ascii"))
        while b"\r\n\r\n" not in self._buf:
            chunk = self._sock.recv(4096)
            if not chunk:
                raise RuntimeError("CDP handshake closed")
            self._buf.extend(chunk)
        header_end = self._buf.index(b"\r\n\r\n") + 4
        del self._buf[:header_end]

    def _recv_exact(self, n: int) -> bytes:
        while len(self._buf) < n:
            chunk = self._sock.recv(max(4096, n - len(self._buf)))
            if not chunk:
                raise RuntimeError("CDP connection closed")
            self._buf.extend(chunk)
        out = bytes(self._buf[:n])
        del self._buf[:n]
        return out

    def _send_text(self, text: str) -> None:
        payload = text.encode("utf-8")
        mask = os.urandom(4)
        header = bytearray([0x81])
        length = len(payload)
        if length < 126:
            header.append(0x80 | length)
        elif length < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", length))
        header.extend(mask)
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        self._sock.sendall(bytes(header) + masked)

    def _recv_message(self) -> dict[str, Any]:
        while True:
            b1, b2 = self._recv_exact(2)
            opcode = b1 & 0x0F
            length = b2 & 0x7F
            if length == 126:
                length = struct.unpack("!H", self._recv_exact(2))[0]
            elif length == 127:
                length = struct.unpack("!Q", self._recv_exact(8))[0]
            payload = self._recv_exact(length)
            if opcode == 0x1:  # text frame
                return json.loads(payload.decode("utf-8"))
            if opcode == 0x8:  # close
                raise RuntimeError("CDP socket closed")

    def call(
        self,
        method: str,
        params: dict[str, Any] | None = None,
        verbose: bool = False,
    ) -> dict[str, Any]:
        req_id = self._next_id
        self._next_id += 1
        self._send_text(json.dumps({"id": req_id, "method": method, "params": params or {}}))
        while True:
            msg = self._recv_message()
            if msg.get("id") == req_id:
                if "error" in msg:
                    raise RuntimeError(f"CDP {method} error: {msg['error']}")
                return msg.get("result", {})
            if verbose and msg.get("method") in (
                "Runtime.consoleAPICalled",
                "Runtime.exceptionThrown",
            ):
                print(f"[CDP {msg['method']}] {json.dumps(msg.get('params', {}))[:400]}")

    def close(self) -> None:
        self._sock.close()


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


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def wait_for_cdp_ws(debug_port: int, timeout_s: float = 15.0) -> str:
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        try:
            with urllib.request.urlopen(
                f"http://127.0.0.1:{debug_port}/json/list", timeout=1
            ) as resp:
                targets = json.loads(resp.read().decode("utf-8"))
                for t in targets:
                    if t.get("type") == "page" and t.get("webSocketDebuggerUrl"):
                        return str(t["webSocketDebuggerUrl"])
        except Exception:
            time.sleep(0.15)
    raise RuntimeError("Timed out waiting for Chrome DevTools Protocol")


def main() -> int:
    parser = argparse.ArgumentParser(description="Capture Flutter Web screenshots.")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT_DIR)
    parser.add_argument("--wait-initial", type=float, default=3.5)
    parser.add_argument("--wait-route", type=float, default=0.8)
    parser.add_argument("--only", help="Only capture a single route name")
    args = parser.parse_args()

    if not (WEB_BUILD_DIR / "index.html").is_file():
        print(
            f"Web build not found at {WEB_BUILD_DIR}. Run 'make fl-web-build' first.",
            file=sys.stderr,
        )
        return 1

    verbose = bool(os.environ.get("VERBOSE_SCREENSHOTS"))
    chrome = find_chrome()
    args.out.mkdir(parents=True, exist_ok=True)
    routes = [r for r in DEFAULT_ROUTES if not args.only or r[0] == args.only]

    handler = functools.partial(AppBaseHandler, directory=str(WEB_BUILD_DIR))
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as httpd:
        http_port = httpd.server_address[1]
        threading.Thread(target=httpd.serve_forever, daemon=True).start()

        debug_port = find_free_port()
        with tempfile.TemporaryDirectory(prefix="songbook_chrome_") as profile_dir:
            proc = subprocess.Popen(
                [
                    chrome,
                    "--headless=new",
                    "--disable-gpu",
                    "--no-sandbox",
                    "--hide-scrollbars",
                    f"--user-data-dir={profile_dir}",
                    f"--remote-debugging-port={debug_port}",
                    "about:blank",
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            try:
                ws_url = wait_for_cdp_ws(debug_port)
                cdp = MinimalCdpClient(ws_url)
                try:
                    cdp.call("Page.enable", verbose=verbose)
                    cdp.call("Runtime.enable", verbose=verbose)

                    first_load = True
                    for viewport_name, (width, height) in VIEWPORTS.items():
                        cdp.call(
                            "Emulation.setDeviceMetricsOverride",
                            {
                                "width": width,
                                "height": height,
                                "deviceScaleFactor": 1,
                                "mobile": viewport_name == "mobile",
                            },
                            verbose=verbose,
                        )
                        for route_name, route_path in routes:
                            url = f"http://127.0.0.1:{http_port}{route_path}"
                            cdp.call("Page.navigate", {"url": url}, verbose=verbose)
                            time.sleep(
                                args.wait_initial if first_load else args.wait_route
                            )
                            first_load = False
                            shot = cdp.call(
                                "Page.captureScreenshot",
                                {"format": "png"},
                                verbose=verbose,
                            )
                            png_bytes = base64.b64decode(shot["data"])
                            out_file = args.out / f"{route_name}_{viewport_name}.png"
                            out_file.write_bytes(png_bytes)
                            print(
                                f"Captured {out_file.relative_to(ROOT)} ({len(png_bytes)} bytes)"
                            )
                finally:
                    cdp.close()
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
        httpd.shutdown()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
