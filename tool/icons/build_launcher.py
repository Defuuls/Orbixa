#!/usr/bin/env python3
"""Draws the neon launcher icon and writes every size the app ships.

    pip install -r tool/icons/requirements.txt
    python3 tool/icons/build_launcher.py

iPhone and iPad icons are opaque squares, because the system rounds them.
Android 8 and later gets a full-bleed background for its own mask, plus a
one-color cut for themed icons. Older Android, Linux and the docs get the
rounded tile, because nothing rounds those.
"""

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "android/app/src/main/res"
IOS = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"

SIZE = 1024
DRAW = 1536  # drawn larger, then scaled down for smooth edges
PINK = (1.0, 0.07, 0.45)
VIOLET = (0.42, 0.16, 1.0)
HOT_CORE = (1.0, 0.86, 0.93)

# The mark, in units where the tile runs from -1 to 1. The in-app mark in
# lib/app/widgets/orbixa_logo.dart has the same proportions.
STAR_REACH = 0.76
STAR_WAIST = 0.13
ORBIT = (0.80, 0.27)
ORBIT_TILT = 32
ORBIT_ARC = (-248, 68)
# In one color the orbit stops at the star's edge, since nothing sets it apart.
FLAT_ORBIT_ARC = (-232, 68)


def star(scale):
    points = []
    for quarter in range(4):
        a = np.radians(90 * quarter + 90)
        p0 = np.array([np.cos(a), np.sin(a)]) * STAR_REACH * scale
        p2 = np.array([-np.sin(a), np.cos(a)]) * STAR_REACH * scale
        bend = (p0 + p2) / 2 * STAR_WAIST
        for t in np.linspace(0, 1, 60):
            points.append((1 - t) ** 2 * p0 + 2 * t * (1 - t) * bend + t * t * p2)
    return points + points[:2]


def orbit(scale, arc=ORBIT_ARC):
    t = np.radians(np.linspace(*arc, 900))
    tilt = np.radians(ORBIT_TILT)
    x, y = ORBIT[0] * scale * np.cos(t), ORBIT[1] * scale * np.sin(t)
    return list(zip(x * np.cos(tilt) - y * np.sin(tilt), x * np.sin(tilt) + y * np.cos(tilt)))


def line(points, width):
    """A round line as a 0 to 1 mask."""
    mask = Image.new("L", (DRAW, DRAW))
    draw = ImageDraw.Draw(mask)
    xy = [((x + 1) / 2 * DRAW, (1 - y) / 2 * DRAW) for x, y in points]
    draw.line(xy, fill=255, width=max(1, round(width) - 2))
    r = width / 2
    for x, y in xy:
        draw.ellipse([x - r, y - r, x + r, y + r], fill=255)
    return np.asarray(mask, np.float32) / 255


def render(scale=1.0):
    """The full-bleed art, with the mark at [scale] of its normal size."""
    ys, xs = np.mgrid[0:DRAW, 0:DRAW].astype(np.float32)
    x, y = (xs + 0.5) / DRAW * 2 - 1, 1 - (ys + 0.5) / DRAW * 2
    wall = np.array([0.045, 0.012, 0.085]) * (1.25 - 0.6 * np.hypot(x, y))[..., None]
    # Faint panels, so the glow has something to land on.
    panels = (0.75 + 0.25 * np.abs(np.sin((x + 1) * np.pi * 3.5)) ** 0.35)[..., None]
    light = np.zeros((DRAW, DRAW, 3))
    for points, width, color in ((orbit(scale), 46, VIOLET), (star(scale), 50, PINK)):
        width *= scale
        tube = gaussian_filter(line(points, width), 1)
        core = gaussian_filter(line(points, width * 0.42), 4 * scale)
        shade = 1 - 0.5 * gaussian_filter(np.roll(tube, (26, 10), (0, 1)), 10)
        glow = sum(
            gaussian_filter(tube, sigma * scale) * strength
            for sigma, strength in ((14, 0.55), (45, 0.8), (130, 1.15))
        )
        color = np.array(color)
        light = light * ((1 - tube) * shade)[..., None]
        light += glow[..., None] * color * panels
        light += tube[..., None] * color * 0.95 + core[..., None] * np.array(HOT_CORE) * 0.85
    art = 1 - np.exp(-(wall * panels + light) * 1.5)
    image = Image.fromarray((np.clip(art, 0, 1) * 255).astype("uint8"))
    return image.resize((SIZE, SIZE), Image.LANCZOS)


def rounded(art):
    mask = Image.new("L", (SIZE * 2, SIZE * 2))
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, SIZE * 2 - 1, SIZE * 2 - 1], SIZE * 2 * 0.225, fill=255)
    tile = art.convert("RGBA")
    tile.putalpha(mask.resize((SIZE, SIZE), Image.LANCZOS))
    return tile


def save(image, path, size):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.resize((size, size), Image.LANCZOS).save(path, optimize=True)


def path_data(points, half, reach):
    """[points] as SVG and Android path data around ([half], [half])."""
    return "M" + "L".join(f"{half + x * reach:.2f},{half - y * reach:.2f}" for x, y in points[::12])


def star_path(half, reach):
    r, w = STAR_REACH * reach, STAR_REACH * reach * STAR_WAIST / 2
    return (
        f"M{half:g},{half - r:.2f}"
        f"Q{half + w:.2f},{half - w:.2f} {half + r:.2f},{half:g}"
        f"Q{half + w:.2f},{half + w:.2f} {half:g},{half + r:.2f}"
        f"Q{half - w:.2f},{half + w:.2f} {half - r:.2f},{half:g}"
        f"Q{half - w:.2f},{half - w:.2f} {half:g},{half - r:.2f}Z"
    )


def write_vectors():
    # 128 is half of the 256 unit canvas, and 147 puts the star's tips at 112.
    paths = "".join(f'\n    <path d="{d}"/>' for d in (star_path(128, 147), path_data(orbit(1, FLAT_ORBIT_ARC), 128, 147)))
    for cut, width in (("mark", 14), ("compact", 18)):
        for suffix, color in (("", "currentColor"), ("-black", "#000000"), ("-white", "#FFFFFF")):
            (ROOT / f"assets/icons/orbixa-outline-{cut}{suffix}.svg").write_text(
                '<?xml version="1.0" encoding="UTF-8"?>\n'
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" fill="none" role="img" aria-labelledby="title">\n'
                '  <title id="title">Orbixa star and orbit</title>\n'
                f'  <g fill="none" stroke="{color}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round">'
                f"{paths}\n  </g>\n</svg>\n"
            )
    # Android shows the middle 66 of 108 units whatever the mask.
    vector = "".join(
        f"""
    <path
        android:pathData="{d}"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="3.6"
        android:strokeLineCap="round"
        android:strokeLineJoin="round" />"""
        for d in (star_path(54, 37), path_data(orbit(1, FLAT_ORBIT_ARC), 54, 37))
    )
    (RES / "drawable/ic_launcher_monochrome.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:width="108dp"\n    android:height="108dp"\n'
        '    android:viewportWidth="108"\n    android:viewportHeight="108">'
        f"{vector}\n</vector>\n"
    )
    adaptive = RES / "mipmap-anydpi-v26/ic_launcher.xml"
    adaptive.parent.mkdir(exist_ok=True)
    adaptive.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@mipmap/ic_launcher_background" />\n'
        '    <foreground android:drawable="@android:color/transparent" />\n'
        '    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />\n'
        "</adaptive-icon>\n"
    )


def main():
    art = render()
    tile = rounded(art)
    # 72 of the 108 units show, so the mark shrinks to match the other icons.
    masked = render(72 / 108)

    for entry in json.loads((IOS / "Contents.json").read_text())["images"]:
        points, scale = float(entry["size"].split("x")[0]), int(entry["scale"][0])
        save(art, IOS / entry["filename"], round(points * scale))
    for density, scale in (("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)):
        save(tile, RES / f"mipmap-{density}/ic_launcher.png", round(48 * scale))
        save(masked, RES / f"mipmap-{density}/ic_launcher_background.png", round(108 * scale))

    icons = ROOT / "assets/icons"
    save(art, icons / "orbixa-app-icon-master-1024.png", SIZE)
    for size in (32, 40, 48, 64, 72, 96, 120, 128, 144, 152, 167, 180, 192, 256, 512, 1024):
        save(tile, icons / f"orbixa-{size}.png", size)
    docs = ROOT / "docs/assets"
    for size in (32, 192):
        save(tile, docs / f"orbixa-{size}.png", size)
    # The README, the wiki and the app bundle know the icon by this name.
    for folder in (icons, docs):
        save(tile, folder / "orbixa_compass_icon.png", 512)
    write_vectors()


if __name__ == "__main__":
    main()
