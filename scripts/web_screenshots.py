#!/usr/bin/env python3
"""Capture headless Chrome screenshots of the built Flutter Web app (/app/).

Zero external Python dependencies (uses stdlib http.server + minimal CDP
WebSocket client). Outputs PNGs into flutter/build/screenshots/.
"""

from __future__ import annotations

import argparse
import base64
import functools
import gzip
import http.server
import json
import math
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
import wave
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
WEB_BUILD_DIR = ROOT / "flutter" / "build" / "web"
DEFAULT_OUT_DIR = ROOT / "flutter" / "build" / "screenshots"

VIEWPORTS = {
    "mobile": (390, 844),
    "desktop": (1280, 800),
    "landscape": (1280, 720),
}

DEFAULT_ROUTES = [
    ("top", "/app/#/top"),
    ("search", "/app/#/search"),
    ("artists", "/app/#/artists"),
    ("latest", "/app/#/latest"),
    ("my_songs", "/app/#/custom-songs"),
    ("playlists", "/app/#/playlists"),
    ("editor", "/app/#/editor/new"),
    ("tutorial", "/app/#/editor-tutorial"),
    ("cast", "/app/#/cast"),
    ("chord_diagrams", "/app/#/chord-diagrams"),
    ("tuner", "/app/#/tuner"),
    ("feedback", "/app/#/feedback"),
    ("settings", "/app/#/settings"),
    ("admin", "/app/#/admin"),
]

SEED_CATALOG_PATH = ROOT / "flutter" / "assets" / "seed" / "catalog.json.gz"


def find_song_route_by_query(
    title_query: str,
    artist_query: str | None = None,
) -> str | None:
    """Find a song route in the bundled seed catalog by title (and optional artist)."""
    if not SEED_CATALOG_PATH.is_file():
        return None
    try:
        with gzip.open(SEED_CATALOG_PATH, "rt", encoding="utf-8") as fh:
            data = json.load(fh)
        songs = data.get("songs") or []
        artists_by_id = {
            str(a.get("id")): str(a.get("name") or "").strip().lower()
            for a in (data.get("artists") or [])
            if isinstance(a, dict) and a.get("id")
        }
        want_title = title_query.strip().lower()
        want_artist = artist_query.strip().lower() if artist_query else None
        exact_match: str | None = None
        partial_match: str | None = None
        for song in songs:
            if not isinstance(song, dict) or not song.get("id"):
                continue
            title = str(song.get("title") or "").strip().lower()
            if want_title != title and want_title not in title:
                continue
            if want_artist:
                artist_names: list[str] = []
                for a in song.get("artists") or []:
                    if isinstance(a, dict) and a.get("name"):
                        artist_names.append(str(a["name"]).strip().lower())
                for aid in song.get("artist_ids") or []:
                    if str(aid) in artists_by_id:
                        artist_names.append(artists_by_id[str(aid)])
                if not any(want_artist in name for name in artist_names):
                    continue
            route = f"/app/#/song/public/{song['id']}"
            if title == want_title:
                exact_match = route
                break
            if partial_match is None:
                partial_match = route
        return exact_match or partial_match
    except Exception:
        return None


def find_sample_song_route(
    lang: str = "en",
    song_title: str | None = None,
    song_artist: str | None = None,
) -> tuple[str, str] | None:
    """Pick a recognizable song with chords from the bundled seed catalog."""
    if song_title:
        matched = find_song_route_by_query(song_title, song_artist)
        if matched:
            return ("song_preview", matched)
        raise RuntimeError(
            f"Song not found in seed catalog: title={song_title!r}, artist={song_artist!r}"
        )
    if not SEED_CATALOG_PATH.is_file():
        return None
    try:
        with gzip.open(SEED_CATALOG_PATH, "rt", encoding="utf-8") as fh:
            data = json.load(fh)
        songs = data.get("songs") or []
        is_pl = lang.lower().startswith("pl")
        preferred_titles = (
            (
                "mój przyjacielu",
                "whisky",
                "wehikuł czasu",
                "autobiografia",
                "list do m.",
                "kołysanka dla nieznajomej",
                "morskie opowieści",
            )
            if is_pl
            else (
                "wish you were here",
                "knockin' on heaven's door",
                "wonderwall",
                "hallelujah",
                "house of the rising sun",
                "hotel california",
            )
        )
        target_lang = "pl" if is_pl else "en"
        by_title = {}
        fallback_lang = None
        for song in songs:
            if not isinstance(song, dict) or not song.get("id"):
                continue
            title = str(song.get("title") or "").strip().lower()
            versions = song.get("versions") or []
            has_chords = any(
                isinstance(v, dict) and "[" in str(v.get("content") or "")
                for v in versions
            )
            if not has_chords:
                continue
            if title in preferred_titles and title not in by_title:
                by_title[title] = str(song["id"])
            if fallback_lang is None:
                langs = {
                    str(v.get("language") or "").lower()
                    for v in versions
                    if isinstance(v, dict)
                }
                if target_lang in langs:
                    fallback_lang = str(song["id"])
        for pref in preferred_titles:
            if pref in by_title:
                return ("song_preview", f"/app/#/song/public/{by_title[pref]}")
        if fallback_lang:
            return ("song_preview", f"/app/#/song/public/{fallback_lang}")
    except Exception:
        return None
    return None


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


def write_tuner_demo_wav(path: Path) -> None:
    """Write a gentle A4 (~440 Hz) guitar-like harmonic tone WAV for fake mic capture."""
    sample_rate = 44100
    duration_s = 3.0
    n_samples = int(sample_rate * duration_s)
    phase = 0.0
    frames = bytearray()
    for i in range(n_samples):
        t = i / sample_rate
        # Gentle pitch glide settling onto A4 (440.0 Hz)
        if t < 1.2:
            freq = 444.0 - 4.0 * (t / 1.2)
        else:
            freq = 440.0 + 0.25 * math.sin(2.0 * math.pi * 1.5 * (t - 1.2))
        phase += 2.0 * math.pi * freq / sample_rate
        # Fundamental + gentle 2nd & 3rd guitar harmonics
        sample = (
            0.65 * math.sin(phase)
            + 0.22 * math.sin(2.0 * phase)
            + 0.10 * math.sin(3.0 * phase)
        )
        val = max(-32767, min(32767, int(sample * 24000)))
        frames.extend(struct.pack("<h", val))
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(bytes(frames))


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
    parser.add_argument(
        "--scale",
        type=float,
        default=1.0,
        help="Device scale factor for screenshots (e.g. 2.0 for retina)",
    )
    parser.add_argument(
        "--lang",
        default="en-US",
        help="Browser locale for UI screenshots (e.g. en-US or pl-PL)",
    )
    parser.add_argument(
        "--viewports",
        default="mobile,desktop",
        help="Comma-separated viewports to capture (mobile,desktop,landscape)",
    )
    parser.add_argument(
        "--light",
        action="store_true",
        help="Switch app to Light theme before capturing screenshots",
    )
    parser.add_argument(
        "--chords-above",
        action="store_true",
        help="Switch chords display style to Chords above before capturing screenshots",
    )
    parser.add_argument(
        "--song-title",
        help="Override song title for song_preview / autoscroll screenshots",
    )
    parser.add_argument(
        "--song-artist",
        help="Optional artist filter for --song-title",
    )
    parser.add_argument(
        "--transpose-song-title",
        help="Optional separate song title for the transpose panel screenshot",
    )
    parser.add_argument(
        "--transpose-song-artist",
        help="Optional artist filter for --transpose-song-title",
    )
    args = parser.parse_args()

    if not (WEB_BUILD_DIR / "index.html").is_file():
        print(
            f"Web build not found at {WEB_BUILD_DIR}. Run 'make web-build' first.",
            file=sys.stderr,
        )
        return 1

    verbose = bool(os.environ.get("VERBOSE_SCREENSHOTS"))
    chrome = find_chrome()
    args.out = args.out.resolve()
    args.out.mkdir(parents=True, exist_ok=True)
    all_routes = list(DEFAULT_ROUTES)
    sample_song = find_sample_song_route(
        args.lang,
        song_title=args.song_title,
        song_artist=args.song_artist,
    )
    transpose_song_path: str | None = None
    if args.transpose_song_title:
        transpose_song_path = find_song_route_by_query(
            args.transpose_song_title,
            args.transpose_song_artist,
        )
        if not transpose_song_path:
            print(
                f"Transpose song not found: {args.transpose_song_title!r} ({args.transpose_song_artist!r})",
                file=sys.stderr,
            )
            return 1
    if sample_song is not None:
        all_routes.insert(0, sample_song)
    routes = [r for r in all_routes if not args.only or r[0] == args.only]
    requested_viewports = [
        v.strip() for v in args.viewports.split(",") if v.strip() in VIEWPORTS
    ]
    if not requested_viewports:
        requested_viewports = list(VIEWPORTS.keys())

    handler = functools.partial(AppBaseHandler, directory=str(WEB_BUILD_DIR))
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as httpd:
        http_port = httpd.server_address[1]
        threading.Thread(target=httpd.serve_forever, daemon=True).start()

        debug_port = find_free_port()
        with tempfile.TemporaryDirectory(prefix="songbook_chrome_") as profile_dir:
            demo_wav = Path(profile_dir) / "tuner_a4.wav"
            write_tuner_demo_wav(demo_wav)
            chrome_env = dict(os.environ)
            if args.lang.lower().startswith("pl"):
                chrome_env["LANG"] = "pl_PL.UTF-8"
                chrome_env["LANGUAGE"] = "pl:pl_PL"
            else:
                chrome_env["LANG"] = "en_US.UTF-8"
                chrome_env["LANGUAGE"] = "en:en_US"
            proc = subprocess.Popen(
                [
                    chrome,
                    "--headless=new",
                    "--disable-gpu",
                    "--no-sandbox",
                    "--hide-scrollbars",
                    f"--lang={args.lang}",
                    f"--accept-lang={args.lang}",
                    "--use-fake-device-for-media-stream",
                    f"--use-file-for-fake-audio-capture={demo_wav}",
                    "--use-fake-ui-for-media-stream",
                    f"--user-data-dir={profile_dir}",
                    f"--remote-debugging-port={debug_port}",
                    "about:blank",
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                env=chrome_env,
            )
            try:
                ws_url = wait_for_cdp_ws(debug_port)
                cdp = MinimalCdpClient(ws_url)
                try:
                    cdp.call("Page.enable", verbose=verbose)
                    cdp.call("Runtime.enable", verbose=verbose)
                    try:
                        cdp.call(
                            "Emulation.setLocaleOverride",
                            {"locale": args.lang},
                            verbose=verbose,
                        )
                    except Exception:
                        pass

                    def dispatch_tap(x: int, y: int) -> None:
                        for ev_type in ("mousePressed", "mouseReleased"):
                            cdp.call(
                                "Input.dispatchMouseEvent",
                                {
                                    "type": ev_type,
                                    "x": x,
                                    "y": y,
                                    "button": "left",
                                    "clickCount": 1,
                                },
                                verbose=verbose,
                            )
                        cdp.call(
                            "Input.dispatchMouseEvent",
                            {"type": "mouseMoved", "x": -10, "y": -10},
                            verbose=verbose,
                        )

                    first_load = True
                    if args.light or args.chords_above:
                        mw, mh = VIEWPORTS["mobile"]
                        cdp.call(
                            "Emulation.setDeviceMetricsOverride",
                            {
                                "width": mw,
                                "height": mh,
                                "deviceScaleFactor": args.scale,
                                "mobile": True,
                            },
                            verbose=verbose,
                        )
                        if args.light:
                            cdp.call(
                                "Page.navigate",
                                {"url": f"http://127.0.0.1:{http_port}/app/#/settings?category=display"},
                                verbose=verbose,
                            )
                            time.sleep(args.wait_initial if first_load else args.wait_route)
                            first_load = False
                            dispatch_tap(195, 236)
                            time.sleep(0.6)
                        if args.chords_above and sample_song is not None:
                            cdp.call(
                                "Page.navigate",
                                {"url": f"http://127.0.0.1:{http_port}{sample_song[1]}"},
                                verbose=verbose,
                            )
                            time.sleep(args.wait_initial if first_load else args.wait_route)
                            first_load = False
                            dispatch_tap(366, 76)
                            time.sleep(0.7)
                            dispatch_tap(185, 360)
                            time.sleep(0.6)
                            dispatch_tap(195, 100)
                            time.sleep(0.5)

                    for viewport_name in requested_viewports:
                        width, height = VIEWPORTS[viewport_name]
                        cdp.call(
                            "Emulation.setDeviceMetricsOverride",
                            {
                                "width": width,
                                "height": height,
                                "deviceScaleFactor": args.scale,
                                "mobile": viewport_name == "mobile",
                            },
                            verbose=verbose,
                        )
                        for route_name, route_path in routes:
                            url = f"http://127.0.0.1:{http_port}{route_path}"
                            cdp.call("Page.navigate", {"url": url}, verbose=verbose)
                            wait_s = args.wait_initial if first_load else args.wait_route
                            if route_name == "tuner":
                                wait_s = max(wait_s, 2.2)
                            time.sleep(wait_s)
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

                            # Capture key interactive sub-panels on mobile for documentation.
                            if viewport_name == "mobile" and route_name == "song_preview":
                                for panel_name, tap_x, tap_y in (
                                    ("transpose", 24, 76),
                                    ("autoscroll", 73, 76),
                                    ("quick_settings", 366, 76),
                                ):
                                    panel_url = (
                                        f"http://127.0.0.1:{http_port}{transpose_song_path}"
                                        if panel_name == "transpose"
                                        and transpose_song_path is not None
                                        else url
                                    )
                                    cdp.call("Page.navigate", {"url": panel_url}, verbose=verbose)
                                    time.sleep(args.wait_route)
                                    dispatch_tap(tap_x, tap_y)
                                    time.sleep(0.7)
                                    panel_shot = cdp.call(
                                        "Page.captureScreenshot",
                                        {"format": "png"},
                                        verbose=verbose,
                                    )
                                    panel_bytes = base64.b64decode(panel_shot["data"])
                                    panel_file = args.out / f"{panel_name}_{viewport_name}.png"
                                    panel_file.write_bytes(panel_bytes)
                                    print(
                                        f"Captured {panel_file.relative_to(ROOT)} ({len(panel_bytes)} bytes)"
                                    )
                            elif (
                                viewport_name == "mobile"
                                and route_name == "chord_diagrams"
                            ):
                                dispatch_tap(292, 84)
                                time.sleep(0.7)
                                det_shot = cdp.call(
                                    "Page.captureScreenshot",
                                    {"format": "png"},
                                    verbose=verbose,
                                )
                                det_bytes = base64.b64decode(det_shot["data"])
                                det_file = args.out / f"chord_detector_{viewport_name}.png"
                                det_file.write_bytes(det_bytes)
                                print(
                                    f"Captured {det_file.relative_to(ROOT)} ({len(det_bytes)} bytes)"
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
