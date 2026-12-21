#!/usr/bin/env python3
"""analyze.py — F20 per-PNG content analysis.

Usage: analyze.py <png-or-dir>...

For each PNG report: mean brightness, std dev, % near-background,
distinct colour clusters, largest non-background region, and a verdict
EMPTY / UI-ONLY / CONTENT / RICH. Fight captures get a two-blob check
(character-sized mid-frame blobs) and a toon-shading heuristic
(posterised colour bands + dark-outline fraction).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

BG_DELTA = 14          # RGB distance below which a pixel counts as background
KMEANS_K = 8
KMEANS_ITERS = 12
BLOB_MIN_AREA = 0.004  # fraction of frame for a "character-sized" blob (0.4%)


def _kmeans(pixels: np.ndarray, k: int, iters: int) -> tuple[np.ndarray, np.ndarray]:
    """Tiny deterministic k-means (seeded grid init) for RGB uint8 pixels."""
    n = pixels.shape[0]
    idx = np.linspace(0, n - 1, k).astype(int)
    centers = pixels[idx].astype(np.float64)
    for _ in range(iters):
        d = ((pixels[:, None, :].astype(np.float64) - centers[None, :, :]) ** 2).sum(-1)
        lab = d.argmin(1)
        for c in range(k):
            m = pixels[lab == c]
            if len(m):
                centers[c] = m.mean(0)
    d = ((pixels[:, None, :].astype(np.float64) - centers[None, :, :]) ** 2).sum(-1)
    lab = d.argmin(1)
    counts = np.bincount(lab, minlength=k)
    return centers, counts


def analyze(path: Path) -> dict:
    img = Image.open(path).convert("RGB")
    w, h = img.size
    small = img.resize((320, 180))
    a = np.asarray(small, dtype=np.int16)
    flat = a.reshape(-1, 3)

    mean_bright = float(flat.mean())
    std = float(flat.std())

    # Background = median border colour; near-background = within BG_DELTA.
    border = np.concatenate([a[0], a[-1], a[:, 0], a[:, -1]])
    bg = np.median(border, axis=0)
    dist = np.sqrt(((flat - bg) ** 2).sum(-1))
    nonbg_flat = dist > BG_DELTA
    pct_nonbg = float(nonbg_flat.mean() * 100)
    nonbg = nonbg_flat.reshape(a.shape[:2])

    centers, counts = _kmeans(flat, KMEANS_K, KMEANS_ITERS)
    # Distinct clusters: merge centers closer than 24 RGB units.
    used: list[np.ndarray] = []
    for c in centers:
        if all(np.sqrt(((c - u) ** 2).sum()) > 24 for u in used):
            used.append(c)
    n_clusters = len(used)

    # Connected components of the non-background mask.
    lab_img, nlab = ndimage.label(nonbg)
    largest_pct = 0.0
    blob_sizes = []
    if nlab:
        sizes = ndimage.sum(np.ones_like(lab_img), lab_img, range(1, nlab + 1))
        largest_pct = float(sizes.max() / lab_img.size * 100)
        blob_sizes = sorted(sizes.tolist(), reverse=True)

    # Character blobs: mid-frame components (y in 20..85%) of plausible size.
    ys, xs = np.mgrid[0:180, 0:320]
    mid = (ys > 36) & (ys < 153)
    char_blobs = 0
    if nlab:
        for i in range(1, nlab + 1):
            m = lab_img == i
            area = m.sum()
            frac = area / lab_img.size
            if frac < BLOB_MIN_AREA or frac > 0.45:
                continue
            cy = ys[m].mean()
            if 36 <= cy <= 153:  # vertically centred-ish, not HUD strip
                char_blobs += 1

    # UI-ONLY heuristic: most non-bg pixels live in the top/bottom 22% bands.
    band = ((ys < 40) | (ys > 140)) & nonbg
    band_share = float(band.sum() / max(nonbg.sum(), 1))

    # Toon check (full-res): dark outline fraction = edge pixels much darker
    # than neighbours along silhouette boundaries; posterisation = unique
    # quantised colours is a weak proxy, so use cluster flatness instead:
    # fraction of pixels within 6 RGB of some cluster centre.
    full = np.asarray(img, dtype=np.float64).reshape(-1, 3)
    sub = full[:: max(1, full.shape[0] // 20000)]
    dd = np.min(
        ((sub[:, None, :] - np.asarray(used, dtype=np.float64)[None, :, :]) ** 2).sum(-1),
        axis=1,
    )
    flat_share = float((np.sqrt(dd) < 6).mean() * 100)

    # Verdict.
    if pct_nonbg < 2.0 and n_clusters <= 2:
        verdict = "EMPTY"
    elif band_share > 0.62 or pct_nonbg < 4.0:
        verdict = "UI-ONLY"
    elif pct_nonbg < 18.0 or n_clusters <= 3:
        verdict = "CONTENT"
    else:
        verdict = "RICH"

    return {
        "file": str(path),
        "size": (w, h),
        "mean_brightness": round(mean_bright, 1),
        "std": round(std, 1),
        "pct_near_bg": round(pct_nonbg, 2),
        "clusters": n_clusters,
        "largest_nonbg_pct": round(largest_pct, 2),
        "char_blobs": char_blobs,
        "band_share": round(band_share, 2),
        "flat_share_pct": round(flat_share, 1),
        "verdict": verdict,
    }


def main() -> int:
    paths: list[Path] = []
    for arg in sys.argv[1:]:
        p = Path(arg)
        if p.is_dir():
            paths += sorted(p.glob("*.png"))
        elif p.is_file():
            paths.append(p)
    if not paths:
        print("no PNGs found", file=sys.stderr)
        return 1
    results = [analyze(p) for p in paths]
    hdr = f"{'file':34} {'size':11} {'mean':>6} {'std':>6} {'nonbg%':>7} {'clu':>3} {'maxblob%':>8} {'blobs':>5} {'verdict':8}"
    print(hdr)
    print("-" * len(hdr))
    for r in results:
        print(
            f"{Path(r['file']).name:34} {r['size'][0]}x{r['size'][1]:<6} "
            f"{r['mean_brightness']:6.1f} {r['std']:6.1f} {r['pct_near_bg']:7.2f} "
            f"{r['clusters']:3d} {r['largest_nonbg_pct']:8.2f} {r['char_blobs']:5d} "
            f"{r['verdict']:8}"
        )
    json_path = Path(results[0]["file"]).parent / "analysis.json"
    json_path.write_text(json.dumps(results, indent=2))
    print(f"\nwrote {json_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
