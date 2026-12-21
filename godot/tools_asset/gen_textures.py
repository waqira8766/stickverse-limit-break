#!/usr/bin/env python3
"""Procedural theme texture generator for the Godot 4.8 rebuild.

Generates the same set of textures as gen_textures.gd (the Godot-native
path) using Pillow, so textures can be produced without running the Godot
editor/import pipeline. All output is original, procedural, 8-bit PNG at
<= 256 px, saved into godot/assets/textures/.

Reproducibility: deterministic (no randomness without a fixed seed).

Usage:
    python3 godot/tools_asset/gen_textures.py [output_dir]
"""
import math
import os
import random
import sys

try:
    from PIL import Image
except ImportError:  # pragma: no cover
    sys.exit("Pillow required: pip install pillow")

SIZE = 256


def save(img: Image.Image, name: str, out_dir: str) -> None:
    path = os.path.join(out_dir, name)
    img.save(path, "PNG", optimize=True)
    print(f"wrote {path} ({img.size[0]}x{img.size[1]})")


def ink_paper_grain() -> Image.Image:
    """Off-white sumi-e paper with fiber grain and subtle mottling."""
    rng = random.Random(1947)
    img = Image.new("L", (SIZE, SIZE), 236)
    px = img.load()
    # Fiber grain: short directional streaks.
    for _ in range(2600):
        x, y = rng.randrange(SIZE), rng.randrange(SIZE)
        length = rng.randint(2, 7)
        dy = rng.choice((-1, 0, 1))
        shade = rng.randint(214, 230)
        for i in range(length):
            xx, yy = x + i, y + i * dy
            if 0 <= xx < SIZE and 0 <= yy < SIZE:
                px[xx, yy] = shade
    # Coarse mottling via blotches.
    for _ in range(240):
        x, y = rng.randrange(SIZE), rng.randrange(SIZE)
        r = rng.randint(4, 18)
        shade = rng.randint(226, 242)
        for yy in range(max(0, y - r), min(SIZE, y + r)):
            span = int(math.sqrt(max(0, r * r - (yy - y) ** 2)))
            for xx in range(max(0, x - span), min(SIZE, x + span)):
                px[xx, yy] = min(px[xx, yy], shade)
    return img.convert("RGB")


def halftone_dots() -> Image.Image:
    """Manga halftone screen: black dots on transparent, 45-degree grid."""
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    px = img.load()
    pitch = 8  # px between dot centers
    radius = 2.4
    diag = math.radians(45)
    cos_d, sin_d = math.cos(diag), math.sin(diag)
    # Range must cover the tile's corners after 45-degree rotation:
    # a corner sits at distance SIZE*sqrt(2)/2 from center in lattice space.
    n = int(SIZE * 0.75 / pitch) + 2
    for i in range(-n, n + 1):
        for j in range(-n, n + 1):
            gx, gy = i * pitch, j * pitch
            cx = gx * cos_d - gy * sin_d + SIZE / 2
            cy = gx * sin_d + gy * cos_d + SIZE / 2
            # Fade dot size with column index for gradient screens.
            scale = 1.0 - 0.65 * ((i + n) / (2 * n))
            r = radius * scale
            x0, x1 = int(cx - r - 1), int(cx + r + 2)
            y0, y1 = int(cy - r - 1), int(cy + r + 2)
            for yy in range(max(0, y0), min(SIZE, y1)):
                for xx in range(max(0, x0), min(SIZE, x1)):
                    dx, dy = xx - cx, yy - cy
                    d = math.sqrt(dx * dx + dy * dy)
                    cov = max(0.0, min(1.0, r - d))
                    if cov > 0:
                        a = int(255 * cov)
                        if a > px[xx, yy][3]:
                            px[xx, yy] = (16, 16, 20, a)
    return img


def cloud_gradient() -> Image.Image:
    """Vertical sky gradient for the cloud-sea skybox band (tileable X)."""
    img = Image.new("RGB", (SIZE, SIZE))
    px = img.load()
    top = (188, 214, 236)
    mid = (226, 238, 246)
    bottom = (248, 250, 252)
    for y in range(SIZE):
        t = y / (SIZE - 1)
        if t < 0.55:
            f = t / 0.55
            c = tuple(int(a + (b - a) * f) for a, b in zip(top, mid))
        else:
            f = (t - 0.55) / 0.45
            c = tuple(int(a + (b - a) * f) for a, b in zip(mid, bottom))
        for x in range(SIZE):
            px[x, y] = c
    # Soft horizontal cloud wisps (sine bands, tileable in X).
    rng = random.Random(88)
    for _ in range(26):
        base_y = rng.randint(40, 220)
        amp = rng.randint(2, 6)
        wl = rng.choice((SIZE, SIZE // 2, SIZE // 4))
        phase = rng.uniform(0, 2 * math.pi)
        bright = rng.randint(6, 14)
        for x in range(SIZE):
            yy = int(base_y + amp * math.sin(2 * math.pi * x / wl + phase))
            if 0 <= yy < SIZE:
                r, g, b = px[x, yy]
                px[x, yy] = (min(255, r + bright), min(255, g + bright), min(255, b + bright))
    return img


def radial_glow() -> Image.Image:
    """White radial glow on transparent, for impact flashes / auras (additive)."""
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    px = img.load()
    c = (SIZE - 1) / 2
    for y in range(SIZE):
        for x in range(SIZE):
            d = math.sqrt((x - c) ** 2 + (y - c) ** 2) / c
            if d >= 1.0:
                continue
            # Hot core, fast falloff, soft outer skirt.
            a = (1.0 - d) ** 2.4
            alpha = int(255 * max(0.0, min(1.0, a)))
            # Slight warm tint toward the rim.
            px[x, y] = (255, min(255, 236 + int(19 * (1 - d))), 224, alpha)
    return img


def ground_crack() -> Image.Image:
    """Dark ground-crack decal with branching fissures on transparent."""
    rng = random.Random(31337)
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    px = img.load()

    def paint(x: float, y: float, r: float, a: int) -> None:
        for yy in range(int(y - r) - 1, int(y + r) + 2):
            for xx in range(int(x - r) - 1, int(x + r) + 2):
                if 0 <= xx < SIZE and 0 <= yy < SIZE:
                    d = math.hypot(xx - x, yy - y)
                    cov = max(0.0, min(1.0, r - d))
                    alpha = int(a * cov)
                    if alpha > px[xx, yy][3]:
                        px[xx, yy] = (24, 22, 26, alpha)

    def fissure(x: float, y: float, angle: float, length: float, width: float, depth: int) -> None:
        steps = int(length)
        for s in range(steps):
            t = s / max(1, steps - 1)
            x += math.cos(angle)
            y += math.sin(angle)
            w = width * (1.0 - 0.75 * t)
            paint(x, y, w, 235)
            if depth > 0 and rng.random() < 0.035:
                branch = angle + rng.choice((-1, 1)) * rng.uniform(0.5, 1.1)
                fissure(x, y, branch, length * rng.uniform(0.3, 0.55), max(0.8, width * 0.6), depth - 1)
            angle += rng.uniform(-0.12, 0.12)

    c = SIZE / 2
    # Impact core then radial fissures.
    paint(c, c, 9, 235)
    for k in range(9):
        angle = 2 * math.pi * k / 9 + rng.uniform(-0.15, 0.15)
        fissure(c, c, angle, rng.randint(70, 108), rng.uniform(1.6, 2.6), 2)
    # Faint dust halo.
    for _ in range(420):
        x, y = rng.uniform(0, SIZE), rng.uniform(0, SIZE)
        if math.hypot(x - c, y - c) < 118 and rng.random() < 0.5:
            paint(x, y, rng.uniform(0.5, 1.4), 46)
    return img


def main() -> None:
    out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures")
    out_dir = os.path.normpath(out_dir)
    os.makedirs(out_dir, exist_ok=True)
    save(ink_paper_grain(), "ink_paper_grain.png", out_dir)
    save(halftone_dots(), "halftone_dots.png", out_dir)
    save(cloud_gradient(), "cloud_gradient.png", out_dir)
    save(radial_glow(), "radial_glow.png", out_dir)
    save(ground_crack(), "ground_crack.png", out_dir)


if __name__ == "__main__":
    main()
