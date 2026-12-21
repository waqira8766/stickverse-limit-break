#!/usr/bin/env python3
"""compare.py — visual regression comparison (PIL + numpy only).

Usage: compare.py <baseline_dir> <current_dir> [report_md]

Thresholds (rationale in godot/docs/VISUAL_REGRESSION.md):
  PASS: MAE < 1.5/255 and differing-pixel ratio < 0.5%
  WARN: below 2x those limits
  FAIL: beyond 2x, or size mismatch / missing current capture
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

MAE_PASS, MAE_WARN = 1.5, 3.0
DIFFPIX_PASS, DIFFPIX_WARN = 0.005, 0.01
CHANNEL_DELTA = 8  # per-channel delta (0-255) considered a real pixel change


def load_rgb(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.int16)


def compare_pair(base: np.ndarray, cur: np.ndarray):
    absd = np.abs(base - cur)
    mae = float(absd.mean())
    diff_mask = absd.max(axis=2) > CHANNEL_DELTA
    return mae, float(diff_mask.mean()), diff_mask


def heatmap(base: np.ndarray, cur: np.ndarray, diff_mask: np.ndarray) -> np.ndarray:
    hm = np.zeros_like(base, dtype=np.uint8)
    dim = (base // 3).astype(np.uint8)          # dimmed "unchanged" backdrop
    hm[...] = dim
    hot = diff_mask
    hm[hot] = np.stack([np.full(hot.sum(), 255),
                        np.zeros(hot.sum(), dtype=np.int16),
                        np.zeros(hot.sum(), dtype=np.int16)], axis=1)
    return np.clip(hm, 0, 255)


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    baseline_dir, current_dir = Path(sys.argv[1]), Path(sys.argv[2])
    write_report = len(sys.argv) > 3
    names = sorted(p.name for p in baseline_dir.glob("*.png"))
    if not names:
        print(f"FAIL: no baselines in {baseline_dir}")
        return 1

    rows, fails, warns = [], [], []
    for name in names:
        cp = current_dir / name
        b = load_rgb(baseline_dir / name)
        if not cp.exists():
            rows.append((name, f"{b.shape[1]}x{b.shape[0]}", "-", None, "FAIL"))
            fails.append(name)
            continue
        c = load_rgb(cp)
        if b.shape != c.shape:
            rows.append((name, f"{b.shape[1]}x{b.shape[0]}", f"{c.shape[1]}x{c.shape[0]}", None, "FAIL size"))
            fails.append(name)
            continue
        mae, ratio, mask = compare_pair(b, c)
        verdict = ("PASS" if mae < MAE_PASS and ratio < DIFFPIX_PASS
                   else "WARN" if mae < MAE_WARN and ratio < DIFFPIX_WARN * 2 else "FAIL")
        rows.append((name, f"{b.shape[1]}x{b.shape[0]}", mae, ratio, verdict))
        if verdict == "FAIL":
            fails.append(name)
        elif verdict == "WARN":
            warns.append(name)
        if write_report:
            hm = heatmap(b, c, mask)
            side = np.concatenate([b.astype(np.uint8), c.astype(np.uint8), hm], axis=1)
            Image.fromarray(side).save(current_dir / f"diff_{name}")

    hdr = f"{'image':<28} {'size':<12} {'MAE':>8} {'diffpx%':>9}  verdict"
    print(hdr)
    print("-" * len(hdr))
    for name, size, mae, ratio, verdict in rows:
        if mae is None:
            print(f"  {name:<26} {size:<12} {'-':>8} {'-':>9}  {verdict}")
        else:
            print(f"  {name:<26} {size:<12} {mae:>8.4f} {ratio*100:>8.4f}%  {verdict}")

    print(f"\n{len(names)} baseline(s): {len(fails)} FAIL, {len(warns)} WARN, "
          f"{len(names) - len(fails) - len(warns)} PASS")
    if write_report:
        lines = ["# Visual Regression Report", "",
                 "| image | size | MAE | diffpx | verdict |",
                 "| --- | --- | --- | --- | --- |"]
        for name, size, mae, ratio, verdict in rows:
            mae_s = f"{mae:.4f}" if mae is not None else "-"
            ratio_s = f"{ratio*100:.4f}%" if ratio is not None else "-"
            lines.append(f"| {name} | {size} | {mae_s} | {ratio_s} | {verdict} |")
        (current_dir.parent / "docs" / "VISUAL_REPORT.md").write_text("\n".join(lines) + "\n")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
