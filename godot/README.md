# Stickverse: Limit Break — Godot 4.8 rebuild

This directory is the **Godot 4.8 rebuild** of the verified browser foundation
that lives in `../src` (TypeScript + Three.js r186 + Jolt WASM). The browser
build is frozen as the behavioral reference; porting, not redesigning, is the
job here. The binding rules for every worker are in
[`CONTRACTS.md`](CONTRACTS.md); module ownership is in the same file.

> **Snapshot status — in progress.** 2026-12-21T08:25Z: 128 `.gd`, 24
> `.gdshader`, 4 topic suites — and still climbing as waves land, so treat every
> count here as a floor. This README records *files that exist*, not runtime
> acceptance. No end-to-end match is verified in Godot yet: sim, combat,
> abilities, HUD and VFX landed, while arenas, audio, ragdolls and rig assembly
> are absent or partial. See [`docs/PARITY.md`](docs/PARITY.md) for the honest
> per-system table and [`CONTRACTS.md`](CONTRACTS.md) for the wave plan.

## Engine

| Item | Value |
| --- | --- |
| Verified engine | **4.8.stable.official.6b1d9928d** (recorded in `docs/EVIDENCE_MANIFEST.md`) |
| Renderer | GL Compatibility (`project.godot`; mobile/web/headless-screenshot target) |
| Main scene | `res://scenes/main.tscn` |
| Autoload | `SvcEvents` → `res://scripts/core/event_bus.gd` (only autoload) |
| Window | 1280×720, handheld orientation 4 (sensor landscape) |
| Local binary used by tooling | `/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64` (not in the repo; override with `$GODOT` / `$GODOT_BIN`) |

## Open and run

```bash
# Point these at your Godot 4.8 binary
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}

"$GODOT" --path godot --editor      # open the project in the editor
"$GODOT" --path godot               # run the main scene
"$GODOT" --headless --path godot --quit   # parse/boot smoke test
```

Workers are instructed **not** to run the editor or the import pass (the
orchestrator owns `project.godot` and integration). If `.godot/` is cold, run
`"$GODOT" --headless --path godot --import` once before headless tests.

`scenes/main.tscn` currently hosts `LightingRig`, `UiService` and roster data
behind availability checks (see `scripts/main.gd`), so the project boots into a
scaffold/menu rather than a fight. Missing subsystems log once and never block
boot.

## Tests

```bash
# Orchestrator suite (Rng, sim constants; grows each wave)
"$GODOT" --headless --path godot -s tests/run_tests.gd

# One topic suite
"$GODOT" --headless --path godot -s tests/combat_data_test.gd
"$GODOT" --headless --path godot -s tests/battle_test.gd
"$GODOT" --headless --path godot -s tests/roster_data_test.gd
"$GODOT" --headless --path godot -s tests/save_migration_test.gd

# Full evidence gate: import + orchestrator suite + every tests/*_test.gd
bash godot/tools_evidence/run_checks.sh
```

Conventions: a suite is a `SceneTree` script that prints
`RESULT: <passed>/<total> passed` and exits non-zero on failure. Pure logic
only — no rendering, no file writes, no wall-clock reads. Module-local suites
also exist next to their code (`scripts/core/core_test.gd`,
`scripts/camera/camera_test.gd`, `scripts/input/input_test.gd`,
`scripts/animation/animation_test.gd`) and are run by explicit path; only
`tests/*_test.gd` is auto-discovered by `run_checks.sh`.

## Evidence capture

All under `godot/tools_evidence/`; requires `xvfb-run` + FFmpeg, and honors
`GODOT`.

```bash
bash godot/tools_evidence/capture_frame.sh main /tmp/opencode/boot.png 1280 720
bash godot/tools_evidence/record_clip.sh main /tmp/opencode/clip 5   # mp4 + 8-frame sheet
"$GODOT" --headless --path godot -s godot/tools_evidence/missing_refs.gd
bash godot/tools_evidence/session_manifest.sh   # refreshes docs/EVIDENCE_MANIFEST.md
```

`capture_frame.sh` renders under Movie Maker (`--write-movie`, `--fixed-fps 60`)
and extracts frame 60; `record_clip.sh` produces an h264/yuv420p mp4 plus a
contact sheet. `run_checks.sh` is the gate (import errors + suites). The
capture/recording scripts deliberately tolerate half-built worker scripts and
only fail if no artifact is produced. Pass criteria live in
[`docs/QA_GODOT.md`](docs/QA_GODOT.md). Artifacts are written to `/tmp/opencode`
and the root `screenshots/` directory is gitignored — do not commit them.

## Export

```bash
bash godot/tools_build/build_linux.sh    # Linux Desktop, embedded PCK, boot smoke test
bash godot/tools_build/build_web.sh      # Web (wasm, single-threaded, GL Compatibility)
bash godot/tools_build/build_android.sh  # soft-fails without Android SDK/JDK17/keystore
bash godot/tools_build/build_all.sh      # all three + summary table
```

Presets (`Linux Desktop`, `Web`, `Android`) are in `export_presets.cfg`. Output
goes to `builds/<platform>/`, which is gitignored, as is
`export_presets.cfg` itself in the current root `.gitignore` — a fresh clone
must recreate presets before exporting (repo hygiene gap, reported to the
orchestrator, not edited here). Existing `builds/web` and `builds/linux`
artifacts were produced before the current wave of modules landed, so their
size/boot evidence is **stale**; rebuild before quoting numbers. Android export
is expected to fail on this image (no SDK/JDK/keystore) and is non-blocking in
`build_all.sh`.

## Directory map

Counts are `.gd`/shader files at the snapshot above; waves are still landing, so
re-count with `find godot/scripts -name '*.gd' | wc -l` rather than trusting a
number forever.

| Path | Contents |
| --- | --- |
| `project.godot`, `export_presets.cfg` | engine config, 3 export presets (orchestrator-owned) |
| `CONTRACTS.md` | binding worker contracts: APIs, JSON schema, ownership, rules |
| `data/fighters/*.json` | 25 fighter files, **325 moves**, **74 forms**, emitted by `../tools/export_roster_godot.mjs` |
| `data/roster_manifest.json` | starters + ids, archetypes, unlock cost, form/move counts |
| `scripts/core` (12) | `rng` (xorshift128), `event_bus`, `sim_constants`, `input_frame`, `fixed_step`, `settings`, `debug_api`, `math_util`, `core_test` |
| `scripts/combat` (5) | `frame_data` (MoveDef), `geometry`, `move_loader`, `arbiter`, `battle` |
| `scripts/fighters` (3) | `fighter_sim.gd` (per-fighter state machine) + `fighter_test.gd` + probe |
| `scripts/animation` (6) | `pose_library`, `clip_compiler`, `animator`, `ik_secondary`, `hashing`, `animation_test` |
| `scripts/ai` (4) | `adaptive_ai`, `habit_tracker`, `move_knowledge`, `profiles` |
| `scripts/camera` (5) | `fight_camera`, `camera_modes`, `cinematic_director`, `shot_rig`, `camera_test` |
| `scripts/input` (7) | `input_source`, `keyboard_source`, `gamepad_source`, `touch_source`, `touch_layout`, `input_manager`, `input_test` |
| `scripts/progression` (6) | `profile`, `mastery`, `upgrades`, `rewards`, `save_store` (+ tests) |
| `scripts/render` (7+) | `geo_kit`, `mesh_bucket`, `rig_style`, `skeleton_factory`, `body_mesh`, `hair_mesh`, `weapon_mesh` — rig assembly, no `FighterView` yet |
| `scripts/render_ext` (4) | `lighting_rig`, `shadow_blob`, `portrait_gen` (SceneTree) |
| `scripts/render_universe` (4+) | per-universe geometry/palette parameters (Naruto, One Piece, …) |
| `scripts/vfx` (8) | `vfx_manager`, `particles` (pooled), `impact`, `trails`, `afterimages`, `layers`, `screen_fx`, `arena_fx` — no aura/zone/decal bodies yet |
| `scripts/abilities` (4+) | `ability_system` (beams, projectiles, zones, teleports, clones, counters, grabs, ults) + `ability_geometry` |
| `scripts/physics_k` | **empty** — no Jolt world, debris or ragdolls |
| `scripts/audio` | **empty** — no procedural SFX/music |
| `scripts/arenas` | **empty** — no stage builder/destructibles |
| `scripts/ui` (12) + `ui/hud` (12) | `ui_service`, `title_screen`, `mode_select`, `touch_controls`, `roster_repository`, `ui_kit`, `ui_nav`, `ui_settings_store`, `ui_screen`; HUD bars/timer/combo/announce/callout/damage layer, `battle_hud`/`hud_side` |
| `scripts/ui_ext` (9) | a11y, focus router, remap panel, round intro, versus (+ scenes) |
| `scripts/training` (5) | training scene/config/dummy, frame-data overlay, hitbox debug |
| `shaders/` (24 `.gdshader`) | toon body/outline, aura, afterimage, trail, impact burst/ring/flash, speedlines, smear, shockwave, zone, projectile, decal, particle add/ink, arena sky + fog |
| `assets/` | procedural textures (`tools_asset/gen_textures.py`), OFL license texts; `audio/` and `portraits/` empty |
| `tests/` (4 topic suites + runner) | `run_tests.gd` (orchestrator), `combat_data_test.gd`, `battle_test.gd`, `roster_data_test.gd`, `save_migration_test.gd` |
| `tools_evidence/` | capture/record/gate/manifest scripts + `missing_refs.gd` |
| `tools_build/` | Linux/Web/Android export scripts |
| `tools_asset/` | deterministic texture generator (Python/Pillow) |
| `tools_perf/` | `perf_probe.gd`, `soak_test.gd`, `run_perf.sh` |
| `scenes/` | `main.tscn`, `training/training.tscn`, `ui/{hud,touch_overlay}.tscn`, `ui_ext/{remap_panel,round_intro,versus}.tscn`, `cine/` |
| `docs/` | `PARITY.md`, `ARCHITECTURE.md`, `QA_GODOT.md`, `ACCESSIBILITY.md`/`BALANCE.md`/`CHARACTER_ART.md`/`CI.md`/`EVIDENCE_MANIFEST.md`/`LIGHTING.md`/`REMAP.md`/`TRAINING.md` |
| `builds/` | gitignored Linux/Web/Android artifacts (stale until re-exported) |

## What is deliberately not here

- **No runtime network requests, no remote assets.** Textures are generated by
  `tools_asset/gen_textures.py`; shaders and rigs are authored in-repo.
- **No ripped or copyrighted game assets**; character names are used for a
  local fan prototype only, and all art/audio/rigs/animation are procedural or
  permissively licensed (OFL/MIT/CC0). The build is **not licensed for
  commercial publication**; an original-name rebrand is required before any
  public commercial release (AGENTS.md, D11).
- **No GPL code**; third-party additions need a row in
  `godot/docs/ATTRIBUTION_GODOT.md` (name, author, license, URL, changes).
  That file does not exist yet even though the contract requires it — the font
  license texts are present, font binaries and rows are not. Treat as open debt.

## Related docs

- [`CONTRACTS.md`](CONTRACTS.md) — APIs, fighter JSON schema, ownership map.
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — sim/presentation layers, one-tick data flow, KO/ragdoll contract.
- [`docs/PARITY.md`](docs/PARITY.md) — browser vs Godot feature matrix and gaps.
- [`docs/QA_GODOT.md`](docs/QA_GODOT.md), [`docs/CI.md`](docs/CI.md) — gates and CI behavior.
