# Stickverse: Limit Break — Godot 4.8 rebuild

This directory is the **Godot 4.8 rebuild** of the verified browser foundation
that lives in `../src` (TypeScript + Three.js r186 + Jolt WASM). The browser
build is frozen as the behavioral reference; porting, not redesigning, is the
job here. The binding rules for every worker are in
[`CONTRACTS.md`](CONTRACTS.md); module ownership is in the same file.

> **Snapshot status — in progress.** 2026-12-21T08:34Z: 153 `.gd`, 24
> `.gdshader`, 9 topic suites — and still climbing as waves land, so treat every
> count here as a floor. This README records *files that exist*, not runtime
> acceptance. No rendered end-to-end match is verified in Godot yet, though
> `tests/fight_test.gd` drives the logic chain (roster → sim → battle → KO →
> rematch) headlessly; sim, combat, abilities, UI screens, HUD, replay, physics
> and VFX landed, while arenas and a `FighterView`/battle scene are the main
> missing seams. See [`docs/PARITY.md`](docs/PARITY.md) for the honest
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

`tests/` holds 9 topic suites (`battle`, `combat_data`, `fight`,
`ko_visibility`, `mobile`, `modes`, `roster_data`, `save_migration`, `vfx`).
`fight_test.gd` is the closest thing to an end-to-end gate today: it drives
roster JSON → `FighterSim` → `Battle` → rounds → KO → rematch headlessly. Conventions: a suite
is a `SceneTree` script that prints `RESULT: <passed>/<total> passed` and exits
non-zero on failure. Pure logic only — no rendering, no file writes, no
wall-clock reads. Module-local suites also exist next to their code
(`scripts/core/core_test.gd`, `camera/camera_test.gd`, `input/input_test.gd`,
`animation/animation_test.gd`, `fighter/fighter_test.gd`, `render/render_test.gd`,
`physics_k/ragdoll_test.gd`, `ai/ai_test.gd`, `abilities/abilities_test.gd`,
`progression/progression_test.gd`, `hud/hud_test.gd`, `ui/…`) and are run by
explicit path; only `tests/*_test.gd` is auto-discovered by `run_checks.sh`.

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
| `scripts/core` (12) | `rng` (xorshift128), `event_bus`, `sim_constants`, `input_frame`, `fixed_step`, `settings`, `debug_api`, `math_util`, `replay`, `state_hash` (+ tests) |
| `scripts/combat` (5) | `frame_data` (MoveDef), `geometry`, `move_loader`, `arbiter`, `battle` |
| `scripts/fighters` (2) | `fighter_sim.gd` (per-fighter state machine) + `fighter_test.gd` |
| `scripts/animation` (6) | `pose_library`, `clip_compiler`, `animator`, `ik_secondary`, `hashing`, `animation_test` |
| `scripts/ai` (5) | `adaptive_ai`, `habit_tracker`, `move_knowledge`, `profiles`, `ai_test` |
| `scripts/camera` (5) | `fight_camera`, `camera_modes`, `cinematic_director`, `shot_rig`, `camera_test` |
| `scripts/cinematics` (3) | `timeline_builder`, `timeline_schema`, `generate_all` — ultimate beat timelines |
| `scripts/input` (7) | `input_source`, `keyboard_source`, `gamepad_source`, `touch_source`, `touch_layout`, `input_manager`, `input_test` |
| `scripts/progression` (6) | `profile`, `mastery`, `upgrades`, `rewards`, `save_store`, `progression_test` |
| `scripts/render` (9) | `rig_builder` (skeleton+meshes+outline), `skeleton_factory`, `body_mesh`, `hair_mesh`, `weapon_mesh`, `rig_style`, `geo_kit`, `mesh_bucket`, `render_test` — no `FighterView` node yet |
| `scripts/render_ext` (6) | `lighting_rig`, `shadow_blob`, `toon_material`, `form_layer`, `stand_rig`, `portrait_gen` (SceneTree) |
| `scripts/render_universe` (6) | per-universe style modules (Dragon Ball, One Piece, Naruto, Bleach, JoJo + dispatcher) |
| `scripts/vfx` (8) | `vfx_manager`, `particles` (pooled), `impact`, `trails`, `afterimages`, `layers`, `screen_fx`, `arena_fx` — no aura/zone/decal bodies yet |
| `scripts/abilities` (4) | `ability_system` (beams, projectiles, zones, teleports, clones, counters, grabs, ults), `ability_geometry`, `cinematic_ultimate`, `abilities_test` |
| `scripts/physics_k` (4) | Jolt world adapter, KO `ragdoll`, lantern `debris_system`, `ragdoll_test` |
| `scripts/audio` (4) | `audio_engine`, `audio_attach` (SvcEvents → cue adapter), `music_director`, `synths` — procedural, zero audio assets |
| `scripts/arenas` (2) | `arena_mesh_util` — procedural mesh/material helpers only; no stage builder or destructible layout yet |
| `scripts/ui` (15) + `ui/hud` (12) | title, mode select, character select, stage select, pause, results, settings, progression screens, `ui_service`, `ui_kit`, `ui_nav`, touch controls; HUD `battle_hud`/side lanes/bars/timer/combo/announce/callout/damage layer/slots + `hud_test` |
| `scripts/ui_ext` (9) | a11y, focus router, icons/portraits gen, progression model, remap panel, roster/stage browsers, round intro, versus |
| `scripts/training` (5) | training scene/config/dummy, frame-data overlay, hitbox debug |
| `scripts/modes` (5) | ladder, mode config, run state, scoring, boss-rush screen |
| `scripts/mobile` (3) | mobile profile, orientation manager, render budget |
| `scripts/replay_ui` (6) | replay browser/library/menu/transport/playback HUD + test |
| `shaders/` (24 `.gdshader`) | toon body/outline, aura, afterimage, trail, impact burst/ring/flash, speedlines, smear, shockwave, zone, projectile, decal, particle add/ink, arena sky + fog |
| `assets/` | 5 procedural textures (`tools_asset/gen_textures.py`), 200 generated select/hero portraits (`render_ext/portrait_gen.gd`), OFL license texts; `audio/` still empty |
| `tests/` (9 topic suites + runner) | `run_tests.gd` (orchestrator), `battle`, `combat_data`, `fight`, `ko_visibility`, `mobile`, `modes`, `roster_data`, `save_migration`, `vfx` |
| `tools_evidence/` | capture/record/gate/manifest scripts + `missing_refs.gd` |
| `tools_build/` | Linux/Web/Android export scripts |
| `tools_asset/` | deterministic texture generator (Python/Pillow) |
| `tools_perf/` | `perf_probe.gd`, `soak_test.gd`, `run_perf.sh` |
| `scenes/` | `main.tscn`, `ui_service.tscn`, 11 screens under `ui/` (title, mode/character/stage select, pause, results, settings, progression, hud, touch), `ui_ext/*`, `modes/boss_rush.tscn`, `replay_ui/replay_browser.tscn`, `training/training.tscn`, `cine/capture.tscn` |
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
