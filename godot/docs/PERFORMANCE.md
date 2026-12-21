# PERFORMANCE.md — Godot rebuild budgets & perf tooling

Ownership: `godot/docs/PERFORMANCE.md` (tools_perf worker).

## Tooling

| File | What it is |
| --- | --- |
| `tools_perf/perf_probe.gd` | `PerfProbe` (Node). In-game rolling-window sampler: fps, frame/process ms, draw calls, object count, video mem + custom `mark(label)` / `count(label, n)` counters. Reports p50/p95/p99, dumps JSON + human table. |
| `tools_perf/soak_test.gd` | SceneTree script. Boots a synthetic loop (Battle scene when it exists, else 24 spinning placeholder cubes), samples per frame for N seconds, detects memory growth, frame spikes and node leaks, writes `tools_perf/reports/soak_<ts>.json` + `.md`. |
| `tools_perf/run_perf.sh` | Shell gate. `quick`=5s, `standard`=30s, `deep`=120s. Prints a CHECK table with PASS/FAIL and exits nonzero on any FAIL. |

`PerfProbe` is **disabled by default** and hard-disabled in exported release
templates (`OS.has_feature("template_release")`); when disabled its
`_process` is never called, so cost is effectively zero. Opt in with
`PerfProbe.new()` + `enable()` from a debug-only boot path.

## How to run

```bash
godot/tools_perf/run_perf.sh quick            # 5 s, desktop budgets
godot/tools_perf/run_perf.sh standard         # 30 s
godot/tools_perf/run_perf.sh deep             # 120 s
FPS_MIN=10 godot/tools_perf/run_perf.sh quick # software-GL CI: relax fps gate
godot/tools_perf/run_perf.sh quick --mobile   # draw-call budget 120 instead of 400
```

## Budgets (enforced by the CHECK table)

| Check | Budget | Notes |
| --- | --- | --- |
| fps p50 | ≥ 60 (desktop target) | Advisory under software GL. |
| draw calls p95 | ≤ 400 desktop, ≤ 120 mobile | Mobile budget is the binding one long-term. |
| object growth | ≤ 0.5 objects/s trend | Unbounded growth = leak (pools, particles, decals). |
| video mem growth | ≤ 64 KiB/s trend | Catches texture/RT leaks. |
| node leak | recursive root-children delta = 0 | Before vs after soak. |
| frame spikes | reported, not gated | Count of frames > max(2.5×p50, 33.3 ms). |

## Interpreting results

- `soak_<ts>.md` is the human summary; `soak_<ts>.json` is machine-readable
  (percentiles, slopes, per-check pass/fail). `SOAK_PASS`/`SOAK_FAIL` is the
  verdict line the shell gate greps.
- Watch **trends**, not absolutes, for memory: the slope gates, not the level.
- Spikes early in the soak are usually shader compilation; the 0.5 s warmup
  discards ramp-up, but the first real battle may still spike once.

## Software-GL caveats (CI / headless machines)

- CI runs under `xvfb-run` with Mesa **llvmpipe** (software rasterizer). On
  the verification machine the placeholder scene measures ~13 fps p50 — that
  is a **rasterizer artifact, not a game regression**. Never gate a milestone
  on fps numbers from llvmpipe; use `FPS_MIN` to mark the run advisory.
- Draw-call counts, object/node counts and memory trends are renderer-
  independent and fully trustworthy under software GL.
- V-Sync is unavailable under xvfb; fps is unthrottled-slow, not vsync-capped.
- Audio falls back to the dummy driver (no ALSA in CI) — harmless here.

## Top optimization candidates (once real content lands)

1. **Draw-call merging** — one `MultiMesh` for static debris/lanterns;
   per-fighter rig meshes batched where material-identical. Budget driver for
   the ≤120 mobile target; measure with `--mobile` soaks.
2. **Particle budgets** — pooled VFX must cap active particles per quality
   preset; add `count("particles_spawned", n)` marks via PerfProbe to catch
   unbounded emission.
3. **Jolt/ragdoll counts** — ragdolls and debris bodies are the main physics
   cost; cap concurrent ragdolls (despawn oldest) and verify with
   `no_object_growth` on deep soaks.
4. **Shader warmup** — first-battle spikes from cel/outline shader
   compilation; pre-warm materials on a loading frame (esp. Web/compat).
5. **Draw-time UI** — HUD via `Control` redraw only on value change; avoid
   per-frame `queue_redraw()` on meters.
6. **Afterimage/trail pooling** — per-attack afterimages are the most likely
   per-frame allocator; pool or they will show up as object-count slope.
