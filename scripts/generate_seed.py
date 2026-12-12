#!/usr/bin/env python3
"""Generate the offline first-launch catalog seed (flutter/assets/seed/catalog.json.gz)
from Songbook API v2. Zero third-party Python dependencies.
"""

from __future__ import annotations

import argparse
import gzip
import json
import sys
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_BASE_URL = "https://songbook.igrek.dev/api/v2"
DEFAULT_OUT_PATH = ROOT / "flutter" / "assets" / "seed" / "catalog.json.gz"


def fetch_json(url: str) -> dict[str, Any]:
    req = urllib.request.Request(
        url,
        headers={
            "Accept": "application/json",
            "User-Agent": "songbook-v2-seed-generator/1.0",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def build_url(base_url: str, path: str, params: dict[str, Any] | None = None) -> str:
    url = f"{base_url.rstrip('/')}{path}"
    if params:
        filtered = {k: v for k, v in params.items() if v is not None and v != ""}
        if filtered:
            url = f"{url}?{urllib.parse.urlencode(filtered)}"
    return url


def fetch_all_songs(base_url: str) -> tuple[dict[str, dict[str, Any]], int, int]:
    songs_by_id: dict[str, dict[str, Any]] = {}
    cursor: str | None = None
    snapshot_revision: int | None = None
    catalog_version = 0

    while True:
        page = fetch_json(
            build_url(base_url, "/catalog/songs", {"limit": 500, "cursor": cursor})
        )
        if snapshot_revision is None:
            snapshot_revision = int(page.get("revision", 0))
            catalog_version = int(page.get("catalog_version", 0))
        for song in page.get("songs", []):
            songs_by_id[song["id"]] = song
        if not page.get("has_more"):
            break
        cursor = page.get("next_cursor")
        if not cursor:
            break

    return songs_by_id, snapshot_revision or 0, catalog_version


def fetch_all_artists(base_url: str) -> dict[str, dict[str, Any]]:
    artists_by_id: dict[str, dict[str, Any]] = {}
    cursor: str | None = None

    while True:
        page = fetch_json(
            build_url(base_url, "/catalog/artists", {"limit": 500, "cursor": cursor})
        )
        for artist in page.get("artists", []):
            artists_by_id[artist["id"]] = artist
        if not page.get("has_more"):
            break
        cursor = page.get("next_cursor")
        if not cursor:
            break

    return artists_by_id


def drain_trailing_changes(
    base_url: str,
    since_revision: int,
    songs_by_id: dict[str, dict[str, Any]],
    artists_by_id: dict[str, dict[str, Any]],
    catalog_version: int,
) -> tuple[int, int]:
    cursor: str | None = None
    last_revision = since_revision

    while True:
        page = fetch_json(
            build_url(
                base_url,
                "/catalog/changes",
                {"since_revision": since_revision, "limit": 500, "cursor": cursor},
            )
        )
        for event in page.get("events", []):
            ev_type = event.get("type")
            data = event.get("data") or {}
            if ev_type == "song.upsert" and data.get("id"):
                songs_by_id[data["id"]] = data
                for artist in data.get("artists", []):
                    if artist.get("id"):
                        artists_by_id[artist["id"]] = artist
            elif ev_type == "song.delete" and data.get("id"):
                songs_by_id.pop(data["id"], None)
            elif ev_type == "artist.upsert" and data.get("id"):
                artists_by_id[data["id"]] = data
            elif ev_type == "artist.delete" and data.get("id"):
                artists_by_id.pop(data["id"], None)
            elif ev_type == "catalog.version" and data.get("version") is not None:
                catalog_version = int(data["version"])
        last_revision = max(last_revision, int(page.get("next_revision", last_revision)))
        if not page.get("has_more"):
            break
        cursor = page.get("next_cursor")
        if not cursor:
            break

    return last_revision, catalog_version


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate gzipped Songbook v2 offline catalog seed.")
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT_PATH)
    args = parser.parse_args()

    manifest = fetch_json(build_url(args.base_url, "/catalog/manifest"))
    songs_by_id, snapshot_rev, catalog_version = fetch_all_songs(args.base_url)
    artists_by_id = fetch_all_artists(args.base_url)
    final_rev, final_version = drain_trailing_changes(
        args.base_url,
        snapshot_rev,
        songs_by_id,
        artists_by_id,
        catalog_version or int(manifest.get("catalog_version", 0)),
    )

    payload = {
        "sync_state": {
            "catalog_version": final_version,
            "schema_version": int(manifest.get("schema_version", 1)),
            "last_revision": final_rev,
            "updated_at": manifest.get("updated_at"),
        },
        "artists": sorted(artists_by_id.values(), key=lambda a: a.get("name", "").lower()),
        "songs": sorted(songs_by_id.values(), key=lambda s: s["id"]),
    }

    raw_bytes = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with gzip.GzipFile(filename="", mode="wb", fileobj=args.out.open("wb"), compresslevel=9, mtime=0) as gz:
        gz.write(raw_bytes)

    gz_size = args.out.stat().st_size
    print(
        f"Wrote {args.out.relative_to(ROOT)}: "
        f"{len(songs_by_id)} songs, {len(artists_by_id)} artists, "
        f"v{final_version} rev {final_rev} "
        f"({len(raw_bytes) / 1024:.1f} KiB raw -> {gz_size / 1024:.1f} KiB gz)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
