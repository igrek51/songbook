#!/usr/bin/env python3
"""Generate modern Songbook v2 banners, Play Store feature graphics, and
captioned device-frame promo screenshots (EN & PL) from captured 2x Web PWA shots.
"""

from __future__ import annotations

import argparse
import math
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SHOTS_EN = ROOT / "flutter" / "build" / "screenshots"
SHOTS_PL = ROOT / "flutter" / "build" / "screenshots_pl"
ICON_PATH = ROOT / "docs" / "icon" / "icon-transparent.png"
FONTS_DIR = ROOT / "flutter" / "assets" / "fonts"

GFX_DIR = ROOT / "docs" / "gfx"
DOCS_ASSETS_DIR = ROOT / "docs" / "pages" / "assets"
DOCS_MOBILE_EN = ROOT / "docs" / "screenshots" / "mobile" / "en"
DOCS_MOBILE_PL = ROOT / "docs" / "screenshots" / "mobile" / "pl"
DOCS_TABLET_7 = ROOT / "docs" / "screenshots" / "tablet7inch"
DOCS_TABLET_10 = ROOT / "docs" / "screenshots" / "tablet10inch"
DOCS_ANDROID_TV = ROOT / "docs" / "screenshots" / "androidtv"
FASTLANE_EN = ROOT / "fastlane" / "metadata" / "android" / "en-US" / "images"
FASTLANE_PL = ROOT / "fastlane" / "metadata" / "android" / "pl-PL" / "images"


def load_font(name: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONTS_DIR / name), size)


def make_gradient_bg(
    width: int,
    height: int,
    top_left: tuple[int, int, int],
    bottom_right: tuple[int, int, int],
    glows: list[tuple[float, float, float, tuple[int, int, int], float]],
) -> Image.Image:
    """Create a smooth diagonal gradient with layered soft radial glows."""
    # Render gradient at 1/4 resolution for speed and smooth bicubic upscaling
    gw = max(2, width // 4)
    gh = max(2, height // 4)
    grad = Image.new("RGBA", (gw, gh))
    px = grad.load()
    for y in range(gh):
        fy = y / max(1, gh - 1)
        for x in range(gw):
            fx = x / max(1, gw - 1)
            t = 0.58 * fy + 0.42 * fx
            r = int(top_left[0] * (1 - t) + bottom_right[0] * t)
            g = int(top_left[1] * (1 - t) + bottom_right[1] * t)
            b = int(top_left[2] * (1 - t) + bottom_right[2] * t)
            px[x, y] = (r, g, b, 255)
    base = grad.resize((width, height), Image.Resampling.BICUBIC)

    for cx_f, cy_f, rad_f, color, alpha in glows:
        layer = Image.new("RGBA", (gw, gh), (0, 0, 0, 0))
        lpx = layer.load()
        cx = cx_f * gw
        cy = cy_f * gh
        rad = rad_f * max(gw, gh)
        inv_rad = 1.0 / max(1.0, rad)
        for y in range(gh):
            dy = (y - cy) * inv_rad
            dy2 = dy * dy
            if dy2 >= 1.0:
                continue
            for x in range(gw):
                dx = (x - cx) * inv_rad
                d2 = dx * dx + dy2
                if d2 < 1.0:
                    falloff = (1.0 - math.sqrt(d2)) ** 2.1
                    a = int(255 * alpha * falloff)
                    lpx[x, y] = (color[0], color[1], color[2], a)
        layer_up = layer.resize((width, height), Image.Resampling.BICUBIC)
        base = Image.alpha_composite(base, layer_up)

    return base


def rounded_mask(width: int, height: int, radius: int) -> Image.Image:
    scale = 2
    m = Image.new("L", (width * scale, height * scale), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle(
        (0, 0, width * scale - 1, height * scale - 1),
        radius=radius * scale,
        fill=255,
    )
    return m.resize((width, height), Image.Resampling.LANCZOS)


def build_phone_mockup(
    screenshot_path: Path,
    screen_width: int,
    bezel: int = 16,
    outer_radius: int = 48,
    rim_color: tuple[int, int, int, int] = (145, 175, 230, 75),
    shadow_blur: int = 34,
    shadow_offset: tuple[int, int] = (0, 22),
) -> tuple[Image.Image, int]:
    """Wrap a screenshot in a sleek dark phone frame with rim highlight and shadow.

    Returns (rgba_image_with_shadow_padding, pad).
    """
    shot = Image.open(screenshot_path).convert("RGBA")
    aspect = shot.height / shot.width
    screen_height = int(round(screen_width * aspect))
    shot = shot.resize((screen_width, screen_height), Image.Resampling.LANCZOS)

    fw = screen_width + bezel * 2
    fh = screen_height + bezel * 2
    inner_radius = max(12, outer_radius - bezel + 4)

    pad = shadow_blur * 2 + max(abs(shadow_offset[0]), abs(shadow_offset[1])) + 8
    canvas = Image.new("RGBA", (fw + pad * 2, fh + pad * 2), (0, 0, 0, 0))

    # Drop shadow
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        (
            pad + shadow_offset[0],
            pad + shadow_offset[1],
            pad + fw + shadow_offset[0],
            pad + fh + shadow_offset[1],
        ),
        radius=outer_radius,
        fill=(2, 6, 16, 175),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(shadow_blur))
    canvas = Image.alpha_composite(canvas, shadow)

    # Frame body
    frame = Image.new("RGBA", (fw, fh), (0, 0, 0, 0))
    fd = ImageDraw.Draw(frame)
    fd.rounded_rectangle(
        (0, 0, fw - 1, fh - 1),
        radius=outer_radius,
        fill=(14, 18, 28, 255),
        outline=rim_color,
        width=2,
    )

    # Subtle inner border around screen
    fd.rounded_rectangle(
        (bezel - 1, bezel - 1, bezel + screen_width, bezel + screen_height),
        radius=inner_radius + 1,
        outline=(255, 255, 255, 26),
        width=1,
    )

    # Paste rounded screenshot
    mask = rounded_mask(screen_width, screen_height, inner_radius)
    frame.paste(shot, (bezel, bezel), mask)

    canvas.alpha_composite(frame, (pad, pad))
    return canvas, pad


def draw_pill(
    canvas: Image.Image,
    x: int,
    y: int,
    text: str,
    font: ImageFont.FreeTypeFont,
    fill: tuple[int, int, int, int],
    outline: tuple[int, int, int, int],
    text_color: tuple[int, int, int, int],
    pad_x: int = 18,
    pad_y: int = 8,
) -> int:
    """Draw a rounded badge pill and return its rendered width."""
    draw = ImageDraw.Draw(canvas)
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    w = tw + pad_x * 2
    h = th + pad_y * 2
    overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    od.rounded_rectangle(
        (0, 0, w - 1, h - 1),
        radius=h // 2,
        fill=fill,
        outline=outline,
        width=1,
    )
    od.text(
        (pad_x - bbox[0], pad_y - bbox[1]),
        text,
        font=font,
        fill=text_color,
    )
    canvas.alpha_composite(overlay, (x, y))
    return w


def render_hero_graphic(width: int, height: int, out_path: Path) -> None:
    """Render modern dark Songbook v2 banner / Play Store feature graphic."""
    bg = make_gradient_bg(
        width,
        height,
        top_left=(11, 18, 34),
        bottom_right=(18, 42, 86),
        glows=[
            (0.18, 0.25, 0.55, (37, 99, 235), 0.32),
            (0.76, 0.52, 0.52, (29, 78, 216), 0.36),
            (0.88, 0.20, 0.34, (239, 68, 68), 0.14),
            (0.62, 0.85, 0.36, (16, 185, 129), 0.12),
        ],
    )

    # Subtle decorative musical staff lines across background
    staff = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    sd = ImageDraw.Draw(staff)
    line_gap = max(12, int(height * 0.036))
    start_y = int(height * 0.62)
    for i in range(5):
        ly = start_y + i * line_gap
        sd.line([(0, ly), (width, ly - int(height * 0.12))], fill=(255, 255, 255, 14), width=1)
    bg = Image.alpha_composite(bg, staff)

    scale = height / 500.0
    is_wide = (width / height) > 2.3
    margin_x = int((56 if is_wide else 42) * (width / 1024.0))

    # Right side: dual phone showcase (tuner behind, song preview hero in front)
    hero_w = int((228 if is_wide else 186) * scale)
    back_w = int(hero_w * 0.88)

    back_phone, back_pad = build_phone_mockup(
        SHOTS_EN / "tuner_mobile.png",
        screen_width=back_w,
        bezel=max(8, int(10 * scale)),
        outer_radius=max(22, int(28 * scale)),
        shadow_blur=max(14, int(20 * scale)),
        shadow_offset=(0, int(14 * scale)),
    )
    back_rot = back_phone.rotate(-8, resample=Image.Resampling.BICUBIC, expand=True)

    front_phone, front_pad = build_phone_mockup(
        SHOTS_EN / "song_preview_mobile.png",
        screen_width=hero_w,
        bezel=max(9, int(11 * scale)),
        outer_radius=max(24, int(32 * scale)),
        shadow_blur=max(18, int(24 * scale)),
        shadow_offset=(0, int(16 * scale)),
    )
    front_rot = front_phone.rotate(4, resample=Image.Resampling.BICUBIC, expand=True)

    # Position phones on the right half with generous breathing room from text
    if is_wide:
        front_x = int(width * 0.69) - front_rot.width // 2
        back_x = int(width * 0.84) - back_rot.width // 2
        front_y = int(height * 0.05) - front_pad // 2
        back_y = int(height * 0.09) - back_pad // 2
    else:
        front_x = int(width * 0.69) - front_rot.width // 2
        back_x = int(width * 0.86) - back_rot.width // 2
        front_y = int(height * 0.07) - front_pad // 2
        back_y = int(height * 0.12) - back_pad // 2

    bg.alpha_composite(back_rot, (back_x, back_y))
    bg.alpha_composite(front_rot, (front_x, front_y))

    # Left side: Icon + Songbook title + tagline + crisp feature pills
    icon_size = int((110 if is_wide else 94) * scale)
    icon_raw = Image.open(ICON_PATH).convert("RGBA")
    bbox = icon_raw.getbbox()
    if bbox:
        icon_raw = icon_raw.crop(bbox)
    icon = icon_raw.resize((icon_size, icon_size), Image.Resampling.LANCZOS)

    # Icon soft shadow
    icon_shadow = Image.new("RGBA", (icon_size + 40, icon_size + 40), (0, 0, 0, 0))
    ish = Image.new("RGBA", (icon_size, icon_size), (0, 0, 0, 150))
    icon_shadow.paste(ish, (20, 24), icon.split()[3])
    icon_shadow = icon_shadow.filter(ImageFilter.GaussianBlur(12))

    # Vertical block sizing
    title_font = load_font("Roboto-Bold.ttf", int((76 if is_wide else 66) * scale))
    sub_font = load_font("Roboto-Medium.ttf", int((24 if is_wide else 20) * scale))
    pill_font = load_font("Roboto-Medium.ttf", int((17 if is_wide else 15) * scale))
    kicker_font = load_font("Roboto-Bold.ttf", int((15 if is_wide else 14) * scale))

    top_y = int(height * (0.16 if is_wide else 0.15))
    draw = ImageDraw.Draw(bg)

    # Top open-source kicker pill
    draw_pill(
        bg,
        margin_x,
        top_y,
        "FREE · AD-FREE · OPEN SOURCE",
        kicker_font,
        fill=(37, 99, 235, 70),
        outline=(96, 165, 250, 130),
        text_color=(191, 219, 254, 255),
        pad_x=int(14 * scale),
        pad_y=int(6 * scale),
    )

    row_y = top_y + int(48 * scale)
    bg.alpha_composite(icon_shadow, (margin_x - 20, row_y - 16))
    bg.alpha_composite(icon, (margin_x, row_y))

    title_x = margin_x + icon_size + int(20 * scale)
    tb = draw.textbbox((0, 0), "Songbook", font=title_font)
    th = tb[3] - tb[1]
    title_y = row_y + (icon_size - th) // 2 - tb[1] - int(3 * scale)
    draw.text((title_x, title_y), "Songbook", font=title_font, fill=(255, 255, 255, 255))

    # Tagline
    tagline = "Chords, Lyrics, Chromatic Tuner & Live SongCast"
    tag_y = row_y + icon_size + int(28 * scale)
    draw.text((margin_x, tag_y), tagline, font=sub_font, fill=(203, 218, 240, 255))

    # Bottom feature pills (wrap neatly on narrower 16:9 / 2:1 layouts so they never touch phones)
    pills_y = tag_y + int(46 * scale)
    max_text_x = int(width * (0.56 if is_wide else 0.54))
    px = margin_x
    py = pills_y
    for label in ("Offline Catalog", "Guitar · Ukulele · Piano", "Web · Android · Desktop"):
        lb = draw.textbbox((0, 0), label, font=pill_font)
        est_w = (lb[2] - lb[0]) + int(28 * scale)
        if px > margin_x and px + est_w > max_text_x:
            px = margin_x
            py += int(42 * scale)
        pw = draw_pill(
            bg,
            px,
            py,
            label,
            pill_font,
            fill=(255, 255, 255, 22),
            outline=(255, 255, 255, 58),
            text_color=(232, 240, 255, 255),
            pad_x=int(14 * scale),
            pad_y=int(8 * scale),
        )
        px += pw + int(10 * scale)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    bg.convert("RGB").save(out_path, format="PNG", optimize=True)
    print(f"Generated {out_path.relative_to(ROOT)} ({width}x{height})")


def render_promo_screenshot(
    screenshot_path: Path,
    kicker: str,
    headline: str,
    subtitle: str,
    accent: tuple[int, int, int],
    out_path: Path,
) -> None:
    """Render a 1080x1920 captioned Play Store phone promo screenshot."""
    W, H = 1080, 1920
    bg = make_gradient_bg(
        W,
        H,
        top_left=(11, 18, 34),
        bottom_right=(18, 38, 76),
        glows=[
            (0.50, 0.16, 0.65, accent, 0.30),
            (0.50, 0.78, 0.68, (30, 64, 175), 0.28),
        ],
    )

    kicker_font = load_font("Roboto-Bold.ttf", 26)
    headline_font = load_font("Roboto-Bold.ttf", 62)
    sub_font = load_font("Roboto-Regular.ttf", 33)

    draw = ImageDraw.Draw(bg)

    # Centered kicker pill
    kb = draw.textbbox((0, 0), kicker, font=kicker_font)
    kw = (kb[2] - kb[0]) + 40
    draw_pill(
        bg,
        (W - kw) // 2,
        74,
        kicker,
        kicker_font,
        fill=(accent[0], accent[1], accent[2], 58),
        outline=(accent[0], accent[1], accent[2], 150),
        text_color=(226, 238, 255, 255),
        pad_x=20,
        pad_y=10,
    )

    # Headline (auto-fit font size if slightly wide)
    h_size = 62
    while h_size > 44:
        headline_font = load_font("Roboto-Bold.ttf", h_size)
        hb = draw.textbbox((0, 0), headline, font=headline_font)
        if (hb[2] - hb[0]) <= W - 104:
            break
        h_size -= 2
    hb = draw.textbbox((0, 0), headline, font=headline_font)
    hw = hb[2] - hb[0]
    draw.text(
        ((W - hw) // 2 - hb[0], 154 - hb[1]),
        headline,
        font=headline_font,
        fill=(255, 255, 255, 255),
    )

    # Subtitle (auto-fit if needed)
    s_size = 33
    while s_size > 24:
        sub_font = load_font("Roboto-Regular.ttf", s_size)
        sb = draw.textbbox((0, 0), subtitle, font=sub_font)
        if (sb[2] - sb[0]) <= W - 110:
            break
        s_size -= 1
    sb = draw.textbbox((0, 0), subtitle, font=sub_font)
    sw = sb[2] - sb[0]
    draw.text(
        ((W - sw) // 2 - sb[0], 246 - sb[1]),
        subtitle,
        font=sub_font,
        fill=(186, 206, 236, 255),
    )

    # Phone mockup centered cleanly below text so the full UI + bottom controls stay visible
    phone, pad = build_phone_mockup(
        screenshot_path,
        screen_width=700,
        bezel=16,
        outer_radius=48,
        rim_color=(165, 195, 245, 90),
        shadow_blur=34,
        shadow_offset=(0, 22),
    )
    px = (W - phone.width) // 2
    py = 328 - pad
    bg.alpha_composite(phone, (px, py))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    bg.convert("RGB").save(out_path, format="PNG", optimize=True)
    print(f"Generated {out_path.relative_to(ROOT)}")


SLIDES_EN = [
    (
        "01.png",
        "song_preview_mobile.png",
        "OFFLINE SONGBOOK",
        "Chords & Lyrics, Ad-Free",
        "Crisp chords above lyrics & 5 display styles",
        (37, 99, 235),
    ),
    (
        "02.png",
        "transpose_mobile.png",
        "INSTANT KEY SHIFT",
        "Transpose & Capo",
        "Auto key detection remembered per song",
        (99, 102, 241),
    ),
    (
        "03.png",
        "chord_diagrams_mobile.png",
        "GUITAR · UKULELE · PIANO",
        "Interactive Chord Diagrams",
        "Multiple voicings with tap-to-play guitar audio",
        (59, 130, 246),
    ),
    (
        "04.png",
        "tuner_mobile.png",
        "BUILT-IN TUNER",
        "Real-Time Chromatic Tuner",
        "Live pitch graph for guitar and any instrument",
        (16, 185, 129),
    ),
    (
        "05.png",
        "autoscroll_mobile.png",
        "HANDS-FREE PLAYING",
        "Smooth Autoscroll",
        "Fine speed control, pedal & volume-key shortcuts",
        (14, 165, 233),
    ),
    (
        "06.png",
        "cast_mobile.png",
        "LIVE JAM SESSIONS",
        "Play Together with SongCast",
        "Sync songs, slides & scrolling across devices",
        (139, 92, 246),
    ),
    (
        "07.png",
        "top_mobile.png",
        "OFFLINE CATALOG",
        "Top Songs & Fast Search",
        "Search titles, artists, or lyrics even offline",
        (37, 99, 235),
    ),
    (
        "08.png",
        "chord_detector_mobile.png",
        "REVERSE CHORD FINDER",
        "Detect Any Chord Shape",
        "Tap guitar frets or piano keys to name chords",
        (236, 72, 153),
    ),
]

SLIDES_PL = [
    (
        "01.png",
        "song_preview_mobile.png",
        "ŚPIEWNIK OFFLINE",
        "Chwyty i teksty bez reklam",
        "Czytelne chwyty nad tekstem i 5 stylów",
        (37, 99, 235),
    ),
    (
        "02.png",
        "transpose_mobile.png",
        "SZYBKA ZMIANA TONACJI",
        "Transpozycja i kapodaster",
        "Wykrywanie tonacji z zapisem dla piosenki",
        (99, 102, 241),
    ),
    (
        "03.png",
        "chord_diagrams_mobile.png",
        "GITARA · UKULELE · PIANINO",
        "Interaktywne diagramy chwytów",
        "Wiele układów z odsłuchem brzmienia po kliknięciu",
        (59, 130, 246),
    ),
    (
        "04.png",
        "tuner_mobile.png",
        "WBUDOWANY STROIK",
        "Stroik chromatyczny na żywo",
        "Dokładny wykres wysokości dla każdego instrumentu",
        (16, 185, 129),
    ),
    (
        "05.png",
        "autoscroll_mobile.png",
        "GRAJ BEZ ODRYWANIA RĄK",
        "Płynne autoprzewijanie",
        "Precyzyjna prędkość, pedał i klawisze głośności",
        (14, 165, 233),
    ),
    (
        "06.png",
        "cast_mobile.png",
        "WSPÓLNE GRANIE NA ŻYWO",
        "Graj razem przez SongCast",
        "Synchronizuj piosenki, slajdy i przewijanie",
        (139, 92, 246),
    ),
    (
        "07.png",
        "top_mobile.png",
        "KATALOG OFFLINE",
        "Hity i szybkie wyszukiwanie",
        "Szukaj po tytule, artyście lub tekście offline",
        (37, 99, 235),
    ),
    (
        "08.png",
        "chord_detector_mobile.png",
        "WYKRYWACZ AKORDÓW",
        "Rozpoznaj dowolny chwyt",
        "Zaznacz progi na gryfie lub klawisze pianina",
        (236, 72, 153),
    ),
]


def render_landscape_promo_screenshot(
    screenshot_path: Path,
    kicker: str,
    headline: str,
    subtitle: str,
    accent: tuple[int, int, int],
    out_path: Path,
    width: int = 1920,
    height: int = 1080,
) -> None:
    """Render a 16:9 captioned landscape tablet/desktop promo screenshot."""
    W, H = width, height
    scale = H / 1080.0
    bg = make_gradient_bg(
        W,
        H,
        top_left=(11, 18, 34),
        bottom_right=(18, 38, 76),
        glows=[
            (0.50, 0.14, 0.62, accent, 0.28),
            (0.50, 0.80, 0.68, (30, 64, 175), 0.26),
        ],
    )

    draw = ImageDraw.Draw(bg)
    kicker_font = load_font("Roboto-Bold.ttf", int(round(20 * scale)))
    kb = draw.textbbox((0, 0), kicker, font=kicker_font)
    kw = (kb[2] - kb[0]) + int(round(36 * scale))
    draw_pill(
        bg,
        (W - kw) // 2,
        int(round(34 * scale)),
        kicker,
        kicker_font,
        fill=(accent[0], accent[1], accent[2], 58),
        outline=(accent[0], accent[1], accent[2], 150),
        text_color=(226, 238, 255, 255),
        pad_x=int(round(18 * scale)),
        pad_y=int(round(7 * scale)),
    )

    h_size = int(round(52 * scale))
    min_h = int(round(36 * scale))
    while h_size > min_h:
        headline_font = load_font("Roboto-Bold.ttf", h_size)
        hb = draw.textbbox((0, 0), headline, font=headline_font)
        if (hb[2] - hb[0]) <= W - int(round(120 * scale)):
            break
        h_size -= max(1, int(round(2 * scale)))
    headline_font = load_font("Roboto-Bold.ttf", h_size)
    hb = draw.textbbox((0, 0), headline, font=headline_font)
    hw = hb[2] - hb[0]
    draw.text(
        ((W - hw) // 2 - hb[0], int(round(86 * scale)) - hb[1]),
        headline,
        font=headline_font,
        fill=(255, 255, 255, 255),
    )

    s_size = int(round(26 * scale))
    min_s = int(round(18 * scale))
    while s_size > min_s:
        sub_font = load_font("Roboto-Regular.ttf", s_size)
        sb = draw.textbbox((0, 0), subtitle, font=sub_font)
        if (sb[2] - sb[0]) <= W - int(round(140 * scale)):
            break
        s_size -= 1
    sub_font = load_font("Roboto-Regular.ttf", s_size)
    sb = draw.textbbox((0, 0), subtitle, font=sub_font)
    sw = sb[2] - sb[0]
    draw.text(
        ((W - sw) // 2 - sb[0], int(round(150 * scale)) - sb[1]),
        subtitle,
        font=sub_font,
        fill=(186, 206, 236, 255),
    )

    screen_w = int(round(1410 * scale))
    frame, pad = build_phone_mockup(
        screenshot_path,
        screen_width=screen_w,
        bezel=max(10, int(round(14 * scale))),
        outer_radius=max(20, int(round(30 * scale))),
        rim_color=(165, 195, 245, 90),
        shadow_blur=max(18, int(round(28 * scale))),
        shadow_offset=(0, int(round(18 * scale))),
    )
    px = (W - frame.width) // 2
    py = int(round(206 * scale)) - pad
    bg.alpha_composite(frame, (px, py))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    bg.convert("RGB").save(out_path, format="PNG", optimize=True)
    print(f"Generated {out_path.relative_to(ROOT)} ({W}x{H})")


def render_tv_screenshot(
    screenshot_path: Path,
    out_path: Path,
    width: int = 1920,
    height: int = 1080,
) -> None:
    """Save a clean full-bleed 16:9 RGB PNG screenshot for Android TV."""
    img = Image.open(screenshot_path).convert("RGB")
    if img.size != (width, height):
        img = img.resize((width, height), Image.Resampling.LANCZOS)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path, format="PNG", optimize=True)
    print(f"Generated {out_path.relative_to(ROOT)} ({width}x{height})")


SLIDES_LANDSCAPE_EN = [
    (
        "01.png",
        "song_preview_landscape.png",
        "OFFLINE SONGBOOK",
        "Chords & Lyrics, Ad-Free",
        "Clean wide layout with chords, transposition & autoscroll",
        (37, 99, 235),
    ),
    (
        "02.png",
        "chord_diagrams_landscape.png",
        "GUITAR · UKULELE · PIANO",
        "Interactive Chord Diagrams",
        "Multiple voicings, tap-to-play audio & reverse chord finder",
        (59, 130, 246),
    ),
    (
        "03.png",
        "tuner_landscape.png",
        "BUILT-IN TUNER",
        "Real-Time Chromatic Tuner",
        "Live pitch graph for guitar and any instrument",
        (16, 185, 129),
    ),
    (
        "04.png",
        "top_landscape.png",
        "TABLET & DESKTOP LAYOUT",
        "Top Songs & Quick Navigation",
        "Side rail with instant access to library, chords & tuner",
        (37, 99, 235),
    ),
    (
        "05.png",
        "search_landscape.png",
        "OFFLINE CATALOG",
        "Fast Full-Text Search",
        "Search titles, artists, or lyrics even offline",
        (99, 102, 241),
    ),
    (
        "06.png",
        "cast_landscape.png",
        "LIVE JAM SESSIONS",
        "Play Together with SongCast",
        "Sync songs, slides & scrolling across phones, tablets & TV",
        (139, 92, 246),
    ),
    (
        "07.png",
        "settings_landscape.png",
        "CUSTOMIZABLE DISPLAY",
        "Themes, Fonts & AMOLED Mode",
        "Tune chord styles, notation, autoscroll & cloud sync",
        (14, 165, 233),
    ),
    (
        "08.png",
        "tutorial_landscape.png",
        "BUILT-IN CHORD GUIDE",
        "Create & Format Custom Songs",
        "Live preview across all 5 chord display styles",
        (236, 72, 153),
    ),
]

SLIDES_LANDSCAPE_PL = [
    (
        "01.png",
        "song_preview_landscape.png",
        "ŚPIEWNIK OFFLINE",
        "Akordy i teksty bez reklam",
        "Czytelny szeroki widok z transpozycją i autoprzewijaniem",
        (37, 99, 235),
    ),
    (
        "02.png",
        "chord_diagrams_landscape.png",
        "GITARA · UKULELE · PIANINO",
        "Interaktywne diagramy akordów",
        "Wiele układów z odsłuchem i rozpoznawaniem akordów",
        (59, 130, 246),
    ),
    (
        "03.png",
        "tuner_landscape.png",
        "WBUDOWANY STROIK",
        "Stroik chromatyczny na żywo",
        "Dokładny wykres wysokości dźwięku dla każdego instrumentu",
        (16, 185, 129),
    ),
    (
        "04.png",
        "top_landscape.png",
        "WIDOK TABLET I DESKTOP",
        "Hity i szybka nawigacja",
        "Pasek boczny z dostępem do biblioteki, akordów i stroika",
        (37, 99, 235),
    ),
    (
        "05.png",
        "search_landscape.png",
        "KATALOG OFFLINE",
        "Szybkie wyszukiwanie",
        "Szukaj po tytule, artyście lub tekście offline",
        (99, 102, 241),
    ),
    (
        "06.png",
        "cast_landscape.png",
        "WSPÓLNE GRANIE NA ŻYWO",
        "Graj razem przez SongCast",
        "Synchronizuj piosenki, slajdy i przewijanie między urządzeniami",
        (139, 92, 246),
    ),
    (
        "07.png",
        "settings_landscape.png",
        "PEŁNA PERSONALIZACJA",
        "Motywy, czcionki i tryb AMOLED",
        "Dostosuj styl akordów, notację, autoprzewijanie i kopie",
        (14, 165, 233),
    ),
    (
        "08.png",
        "tutorial_landscape.png",
        "PORADNIK FORMATOWANIA",
        "Twórz i formatuj własne piosenki",
        "Podgląd na żywo we wszystkich 5 stylach wyświetlania",
        (236, 72, 153),
    ),
]


def _clear_pngs(directory: Path) -> None:
    directory.mkdir(parents=True, exist_ok=True)
    for old_png in directory.glob("*.png"):
        old_png.unlink()


def generate_large_screen_assets(shots_en: Path, shots_pl: Path) -> None:
    """Generate 7-inch tablet, 10-inch tablet/desktop, and Android TV screenshots + TV banner."""
    # Clear old EN docs screenshot sets first
    for doc_dir in (DOCS_TABLET_7, DOCS_TABLET_10, DOCS_ANDROID_TV):
        _clear_pngs(doc_dir)

    for fl_dir, shots_dir, slides, write_docs in (
        (FASTLANE_EN, shots_en, SLIDES_LANDSCAPE_EN, True),
        (FASTLANE_PL, shots_pl, SLIDES_LANDSCAPE_PL, False),
    ):
        seven_dst = fl_dir / "sevenInchScreenshots"
        ten_dst = fl_dir / "tenInchScreenshots"
        tv_dst = fl_dir / "tvScreenshots"
        for d in (seven_dst, ten_dst, tv_dst):
            _clear_pngs(d)

        for out_name, src_name, kicker, headline, subtitle, accent in slides:
            src_path = shots_dir / src_name
            if not src_path.is_file():
                raise FileNotFoundError(f"Missing landscape capture: {src_path}")

            seven_out = (DOCS_TABLET_7 / out_name) if write_docs else (seven_dst / out_name)
            render_landscape_promo_screenshot(
                src_path,
                kicker,
                headline,
                subtitle,
                accent,
                seven_out,
                width=1920,
                height=1080,
            )
            if write_docs:
                shutil.copy2(seven_out, seven_dst / out_name)

            ten_out = (DOCS_TABLET_10 / out_name) if write_docs else (ten_dst / out_name)
            render_landscape_promo_screenshot(
                src_path,
                kicker,
                headline,
                subtitle,
                accent,
                ten_out,
                width=2560,
                height=1440,
            )
            if write_docs:
                shutil.copy2(ten_out, ten_dst / out_name)

            tv_out = (DOCS_ANDROID_TV / out_name) if write_docs else (tv_dst / out_name)
            render_tv_screenshot(src_path, tv_out, width=1920, height=1080)
            if write_docs:
                shutil.copy2(tv_out, tv_dst / out_name)

        tv_banner_src = GFX_DIR / "feature-1280x720.png"
        if tv_banner_src.is_file():
            shutil.copy2(tv_banner_src, fl_dir / "tvBanner.png")
            print(f"Synced {(fl_dir / 'tvBanner.png').relative_to(ROOT)} (1280x720)")

        print(f"Synced 7-inch, 10-inch/desktop, and TV screenshots to {fl_dir.relative_to(ROOT)}")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Generate Songbook banners and Google Play Store promo screenshots."
    )
    parser.add_argument("--shots-en", type=Path, default=SHOTS_EN)
    parser.add_argument("--shots-pl", type=Path, default=SHOTS_PL)
    parser.add_argument(
        "--store-screenshots-only",
        action="store_true",
        help="Only regenerate Play Store promo screenshots (skip banners/feature graphics)",
    )
    parser.add_argument(
        "--large-screens-only",
        action="store_true",
        help="Only regenerate tablet (7-inch, 10-inch/desktop) and Android TV assets",
    )
    args = parser.parse_args()

    shots_en = args.shots_en.resolve()
    shots_pl = args.shots_pl.resolve()

    if args.large_screens_only:
        generate_large_screen_assets(shots_en, shots_pl)
        return 0

    # 1. Banners & Play Store feature graphics
    if not args.store_screenshots_only:
        render_hero_graphic(1280, 440, GFX_DIR / "banner.png")
        render_hero_graphic(1024, 500, GFX_DIR / "feature-1024x500.png")
        render_hero_graphic(1280, 720, GFX_DIR / "feature-1280x720.png")
        shutil.copy2(GFX_DIR / "banner.png", DOCS_ASSETS_DIR / "banner.png")
        print(f"Synced {(DOCS_ASSETS_DIR / 'banner.png').relative_to(ROOT)}")

    # 2. Captioned Play Store phone screenshots (EN + PL)
    for out_name, src_name, kicker, headline, subtitle, accent in SLIDES_EN:
        render_promo_screenshot(
            shots_en / src_name,
            kicker,
            headline,
            subtitle,
            accent,
            DOCS_MOBILE_EN / out_name,
        )
    for out_name, src_name, kicker, headline, subtitle, accent in SLIDES_PL:
        render_promo_screenshot(
            shots_pl / src_name,
            kicker,
            headline,
            subtitle,
            accent,
            DOCS_MOBILE_PL / out_name,
        )

    # 3. Sync captioned screenshots + featureGraphic into Fastlane metadata (en-US & pl-PL)
    for fl_dir, src_dir in ((FASTLANE_EN, DOCS_MOBILE_EN), (FASTLANE_PL, DOCS_MOBILE_PL)):
        shots_dst = fl_dir / "phoneScreenshots"
        shots_dst.mkdir(parents=True, exist_ok=True)
        for old_png in shots_dst.glob("*.png"):
            old_png.unlink()
        for idx in range(1, 9):
            fname = f"0{idx}.png"
            shutil.copy2(src_dir / fname, shots_dst / fname)
        if not args.store_screenshots_only:
            shutil.copy2(GFX_DIR / "feature-1024x500.png", fl_dir / "featureGraphic.png")
        print(f"Synced 8 promo screenshots to {fl_dir.relative_to(ROOT)}")

    generate_large_screen_assets(shots_en, shots_pl)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
