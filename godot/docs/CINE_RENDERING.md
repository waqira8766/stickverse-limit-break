# Cinematic rendering (W52)

Frame-level synchronized cutscene capture for the Godot 4.8 rebuild
(requirements 74–76). Deterministic, loop-free: fixed 5-beat timeline at
60 Hz, no RNG, no wall-clock reads in the harness.

## Components

| File | Role |
| --- | --- |
| `tools_cine/capture_scene.gd` + `scenes/cine/capture.tscn` | Self-contained capture harness |
| `tools_cine/render_cinematic.sh` | One fighter → mp4 |
| `tools_cine/make_contact_sheet.sh` | mp4 → 8-frame grid PNG + 1 s GIF |
| `tools_cine/batch_all.sh` | All 25 fighters → `cinematics_out/` |
| `cinematics_out/` | Render output (gitignored) |

## Harness behavior

`scenes/cine/capture.tscn` builds a stage (environment, sun, floor), a
letterboxed camera (two `ColorRect` bars via `CanvasLayer`), and a rig:

- **RigBuilder (W6) seam**: instantiated through `ClassDB.class_exists`
  / `ClassDB.instantiate("RigBuilder")` when registered; otherwise a
  stylized placeholder stickman (capsule torso/head + cylinder limbs)
  is built from primitives and posed per beat.
- **FightCamera (W17) seam**: used if ClassDB knows it; otherwise a plain
  `Camera3D` is driven by the beat keyframes (`look_at` per frame).
- **Timeline (W24) seam**: consumes `res://data/cinematics/<id>.json`
  when present (`{"beats": [{"t", "camPos", "camTarget", "pose"}, ...]}`),
  otherwise plays the built-in 5-beat demo timeline
  (idle → punch → kick → charge → hero pull-back).

## Commands

```bash
# One fighter (default 60 fps, 1920x1080)
godot/tools_cine/render_cinematic.sh goku out/goku.mp4 \
  [--fps 60] [--res 1280x720] [--timecode]

# Review artifacts
godot/tools_cine/make_contact_sheet.sh out/goku.mp4   # → goku.sheet_grid.png, goku.sheet_preview.gif

# All 25 fighters: 5 s @ 1280x720 each → godot/cinematics_out/
godot/tools_cine/batch_all.sh                          # prints id | duration | size | ok
```

## Output specs

- **Capture**: Godot Movie Maker, lossless AVI (MJPEG) at `--fixed-fps`,
  driven under `xvfb-run` (software GL). Deleted after encode.
- **Final**: h264 **high profile**, `yuv420p`, **CRF 18**, `-preset medium`,
  `+faststart`. 300 frames @ 60 fps → exactly 5.0 s.
- Optional `--timecode` burns `%{pts:hms}` via `drawtext` (bottom center).
- Contact sheet: 8 evenly-sampled frames, `tile=4x2`; GIF is the first
  1 s at 10 fps, 480px wide, palette-optimized.

## Swap in hand-authored timelines

Drop `godot/data/cinematics/<id>.json` — the harness picks it up on next
render, replacing the demo beats. Camera positions/targets are
`Vector3(x, y, z)` in the tscn's world space; `pose` is one of
`idle | punch | kick | charge | hero`.

## Performance (software GL / llvmpipe)

Rendering is **much slower than realtime**: measured ~2 min of render for
a 5 s clip (≈ 205 ms/frame CPU + 229 ms/frame GPU + 50 ms/frame encode,
~4% of realtime). Batch (25 × 5 s @ 720p) is roughly 45–60 min. This is
expected under xvfb; GPU-accelerated contexts will be far faster.

## Determinism

- Fixed beat keys and `smoothstep` camera easing; pose and camera are
  pure functions of simulation time.
- `fixed-fps` + Movie Maker decouple rendering from wall-clock.
- No loops, no `Math.random`-equivalent, no `performance.now`-equivalent.
