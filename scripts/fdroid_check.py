#!/usr/bin/env python3
"""Automated F-Droid compliance and Fastlane metadata verification for Songbook v2."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FLUTTER = ROOT / "flutter"
FASTLANE = ROOT / "fastlane" / "metadata" / "android"

BANNED_TOKENS = (
    "com.google.gms",
    "com.google.firebase",
    "firebase_",
    "crashlytics",
    "google_mobile_ads",
    "admob",
    "in_app_purchase",
    "com.android.billingclient",
    "play-services",
    "google_sign_in",
)

BANNED_FILENAMES = (
    "google-services.json",
    "key.properties",
    ".keystore.properties",
)

BANNED_EXTENSIONS = (".jks", ".keystore", ".p12")

ALLOWED_FONT_PREFIXES = ("Roboto", "NotoSerif")


def main() -> int:
    errors: list[str] = []
    checks: list[str] = []

    # 1. GPL-3.0 license check
    license_file = ROOT / "LICENSE"
    if not license_file.is_file():
        errors.append("Missing root LICENSE file.")
    else:
        text = license_file.read_text(encoding="utf-8", errors="ignore")
        if "GNU GENERAL PUBLIC LICENSE" not in text or "Version 3" not in text:
            errors.append("Root LICENSE does not appear to be GPL-3.0.")
        else:
            checks.append("GPL-3.0 LICENSE verified")

    # 2. Scan Flutter dependencies and Android config for proprietary SDKs
    scan_files = [
        FLUTTER / "pubspec.yaml",
        FLUTTER / "pubspec.lock",
        FLUTTER / "android" / "app" / "build.gradle.kts",
        FLUTTER / "android" / "build.gradle.kts",
        FLUTTER / "android" / "settings.gradle.kts",
        FLUTTER / "android" / "app" / "src" / "main" / "AndroidManifest.xml",
    ]
    for path in scan_files:
        if not path.is_file():
            errors.append(f"Expected file missing: {path.relative_to(ROOT)}")
            continue
        content = path.read_text(encoding="utf-8", errors="ignore").lower()
        for token in BANNED_TOKENS:
            if token in content:
                errors.append(
                    f"Proprietary/non-FOSS token '{token}' found in {path.relative_to(ROOT)}"
                )
    checks.append("Zero proprietary Google Play / Firebase / AdMob / Billing dependencies")

    # 3. Check for secrets / keystores inside flutter/
    for item in FLUTTER.rglob("*"):
        if any(part in (".dart_tool", "build", ".gradle") for part in item.parts):
            continue
        if item.name in BANNED_FILENAMES or item.suffix.lower() in BANNED_EXTENSIONS:
            errors.append(f"Secret or keystore file present in flutter/: {item.relative_to(ROOT)}")
    checks.append("No committed secrets or keystores inside flutter/")

    # 4. Bundled font license check
    fonts_dir = FLUTTER / "assets" / "fonts"
    if not fonts_dir.is_dir():
        errors.append("Missing flutter/assets/fonts/ directory.")
    else:
        fonts = sorted(fonts_dir.glob("*.ttf")) + sorted(fonts_dir.glob("*.otf"))
        if not fonts:
            errors.append("No bundled fonts found in flutter/assets/fonts/.")
        for font in fonts:
            if not font.name.startswith(ALLOWED_FONT_PREFIXES):
                errors.append(f"Unverified font license for {font.relative_to(ROOT)}")
        checks.append(f"Bundled FOSS fonts verified ({len(fonts)} files)")

    # 5. Fastlane metadata validation (en-US and pl-PL)
    version_code = "2000"
    pubspec_p = FLUTTER / "pubspec.yaml"
    if pubspec_p.is_file():
        m = re.search(
            r"^version:\s*\S+\+(\d+)\s*$",
            pubspec_p.read_text(encoding="utf-8", errors="ignore"),
            re.MULTILINE,
        )
        if m:
            version_code = m.group(1)

    for locale in ("en-US", "pl-PL"):
        loc_dir = FASTLANE / locale
        title_p = loc_dir / "title.txt"
        short_p = loc_dir / "short_description.txt"
        full_p = loc_dir / "full_description.txt"
        changelog_p = loc_dir / "changelogs" / f"{version_code}.txt"

        for req in (title_p, short_p, full_p, changelog_p):
            if not req.is_file():
                errors.append(f"Missing Fastlane file: {req.relative_to(ROOT)}")

        if title_p.is_file():
            title = title_p.read_text(encoding="utf-8").strip()
            if not title or len(title) > 30:
                errors.append(f"{locale} title.txt length invalid ({len(title)} chars, max 30)")
        if short_p.is_file():
            short = short_p.read_text(encoding="utf-8").strip()
            if not short or len(short) > 80:
                errors.append(
                    f"{locale} short_description.txt exceeds 80 chars ({len(short)} chars)"
                )
        if full_p.is_file():
            full = full_p.read_text(encoding="utf-8").strip()
            if not full or len(full) > 4000:
                errors.append(
                    f"{locale} full_description.txt length invalid ({len(full)} chars, max 4000)"
                )
        if changelog_p.is_file():
            changelog = changelog_p.read_text(encoding="utf-8").strip()
            if not changelog or len(changelog) > 500:
                errors.append(
                    f"{locale} changelogs/{version_code}.txt length invalid ({len(changelog)} chars, max 500)"
                )

    shot_counts: list[str] = []
    for locale in ("en-US", "pl-PL"):
        shots_dir = FASTLANE / locale / "images" / "phoneScreenshots"
        shots = sorted(shots_dir.glob("*.png")) if shots_dir.is_dir() else []
        if len(shots) < 2:
            errors.append(
                f"Expected at least 2 phone screenshots in fastlane/metadata/android/{locale}/images/phoneScreenshots/"
            )
        else:
            shot_counts.append(f"{locale}:{len(shots)}")
    if len(shot_counts) == 2:
        checks.append(
            f"Fastlane en-US + pl-PL metadata, changelog {version_code}.txt & screenshots ({', '.join(shot_counts)}) verified"
        )

    if errors:
        print("F-Droid compliance check FAILED:")
        for err in errors:
            print(f"  [FAIL] {err}")
        return 1

    print("F-Droid compliance check PASSED:")
    for ok in checks:
        print(f"  [OK] {ok}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
