# Visual Regression System

Deterministic presentation checks for the Godot 4.8 build. Tools live in
`godot/tools_visual/`, committed reference frames in `godot/docs/baselines/`.

## Procedure

1. **Capture baselines** (intentional, reviewed):
   ```bash
   bash godot/tools_visual/capture_baselines.sh [out_dir]
   ```
   Renders every scene listed in the script's `SCENES` array at fixed
   1280x720 under xvfb + Movie Maker (fixed 60 fps), extracts frame 57
   (~1.0 s, after warmup) via ffmpeg `-sseof` last-frame extraction, and
   saves `<name>.png`. Default out_dir: `godot/docs/baselines/`.

2. **Check against baselines**:
   ```bash
   python3 godot/tools_visual/compare.py <baseline_dir> <current_dir> [report_md]
   ```
   or run capture + compare end-to-end:
   ```bash
   bash godot/tools_visual/run_visual_checks.sh
   ```
   Writes `godot/docs/VISUAL_REPORT.md` and exits nonzero on FAIL.

3. **Update baselines only intentionally.** Re-run step 1, inspect the diff
   PNGs, and commit the new PNGs with a message explaining the visual change
   (e.g. "baseline update: hud energy bar restyle"). Never bundle baseline
   refreshes with unrelated code changes.

## Thresholds

| Verdict | Condition |
| --- | --- |
| PASS | MAE < 1.5/255 AND differing-pixel ratio < 0.5% |
| WARN | below 2x the FAIL limits (MAE < 3.0, diffpx < 1.0%) |
| FAIL | beyond 2x limits, size mismatch, or missing current capture |

Rationale: Godot's renderer is not bit-exact across runs (GPU driver
scheduling, float rounding), so a small nonzero MAE is expected. MAE < 1.5
per channel keeps noise ~0.6% of full scale, while real layout/color
regressions push MAE well above 3. A pixel counts as "differing" when any
channel changes by > 8/255 — imperceptible dithering is ignored.

## Known nondeterminism

- **Shader compile timing** does not affect pixels (Movie Maker mode forces
  fixed 60 fps simulation; frames are written after the pipeline completes),
  but wall-clock duration of a capture varies. Do not compare timings, only
  frames.
- Any scene whose visuals depend on `Time`/wall clock, unseeded RNG or
  per-run seeding will flake. Keep scene visuals driven by the deterministic
  simulation RNG (`Rng`, xorshift, seeded per match) or fixed seeds.
- `main.png`, `training.png` captured from live scenes are stable across
  runs; pure-UI scenes (`versus`, `touch_overlay`, `round_intro`) are static
  and byte-stable.

## Current baselines (1280x720)

`main.png`, `training.png`, `ui_hud.png`, `ui_touch_overlay.png`,
`ui_ext_remap_panel.png`, `ui_ext_round_intro.png`, `ui_ext_versus.png`.

Self-comparison of the committed set yields MAE 0.0000 / diffpx 0.0000 for
all 7 (exact match, as expected for identical inputs).

## CI hook

Wire into CI after `npm run verify` (or standalone):

```yaml
- name: Visual regression
  run: |
    xvfb-run -a bash godot/tools_visual/capture_baselines.sh /tmp/vr_current
    python3 godot/tools_visual/compare.py godot/docs/baselines /tmp/vr_current
```

Nonzero exit fails the build. Requires: Godot 4.8 binary at
`/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64` (override with
`GODOT=`), `xvfb-run`, `ffmpeg`, Python 3 with `numpy` + `Pillow`.
