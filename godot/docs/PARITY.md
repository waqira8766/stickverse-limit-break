# Parity — browser build vs Godot 4.8 rebuild

What the frozen browser foundation (`../src`) has, what the Godot rebuild
(`godot/`) has today, and what the orchestrator still owes. This table is the
planning artifact: it is deliberately pessimistic.

**Method.** Browser status is taken from the verified foundation closure
(`MEMORY.md`, `ROADMAP.md`, `docs/BALANCE.md`): 25 fighters, 325 moves, 775
clips, 74 forms, 190 unit/integration tests, 17 Playwright specs. Godot status
is taken from **files present on disk** at the snapshot below — this worker does
not run Godot, so "landed" means "script exists and is reviewed by its owner",
not "verified in play". Wave modules are landing concurrently; re-count before
trusting a number.

**Snapshot:** 2026-12-21T08:25Z — 128 `.gd` under `godot/scripts/` (still
climbing), 24 `.gdshader`, 4 topic suites in `godot/tests/`, 25 fighter JSONs
(325 moves, 74 forms). Counts are floors, not final.

## 1. System matrix

| # | System | Browser (`src/`) | Godot evidence on disk | Godot status |
| --- | --- | --- | --- | --- |
| 1 | Roster data (25 fighters) | **Done, verified** — 25 specs, 0 factory errors | `data/fighters/*.json` **25 files**, `data/roster_manifest.json`, `combat/move_loader.gd`, `tests/roster_data_test.gd` | **Done (data)** — loaders + schema tests present |
| 2 | Move data (325 moves) | **Done, verified** — 8 normals + 4 specials + ultimate each | 325 moves inside the 25 JSONs; `combat/frame_data.gd` (`MoveDef`), `combat/geometry.gd`, `tests/combat_data_test.gd` (98 checks) | **Done (data)** |
| 3 | Clips (775 procedural) | **Done, verified** — `ClipFactory` | `animation/pose_library.gd`, `clip_compiler.gd`, `animator.gd`, `ik_secondary.gd`, `hashing.gd`, `animation_test.gd` | **In flight** — compiler exists, no rig consumer yet |
| 4 | Forms (74) | **Done, verified baseline** — stats + aura + one upgraded special; per-form movesets are documented debt (D13) | 74 `forms` entries in JSON; no form layer/aura node in `scripts/` | **In flight** — data only |
| 5 | Fighter sim | **Done, verified** — `FighterSim.ts` | `fighters/fighter_sim.gd` + `fighter_test.gd` (+ probe) | **In flight** — not yet exercised through `Battle` in a scene |
| 6 | Combat rules (block/parry/guard/combo/hitstop/KO) | **Done, verified** — unit + determinism tests | `combat/arbiter.gd` (pure), `combat/battle.gd` (phase machine, timer, pushbox, KO), `combat/geometry.gd`, `tests/battle_test.gd` (93 checks incl. same-input determinism) | **In flight** — suite exists, not run by this doc worker; no scene-level replay acceptance |
| 7 | Abilities (projectiles/zones/teleports/counters/ults) | **Done, verified** — 4 specials + cinematic ultimate per fighter | `abilities/ability_system.gd` (beam/projectile/zone/teleport/clone/buff/barrage/stand/slam/meteor/counter/grab/ultimate) + `ability_geometry.gd`; Battle `ability_resolver` seam; `camera/cinematic_director.gd`, `shot_rig.gd` | **In flight** — bodies landed; no dedicated suite, ultimate timelines not wired to camera |
| 8 | AI (adaptive, habit model, punish) | **Done, verified** — AI-vs-AI 36–64 hits with KOs | `ai/adaptive_ai.gd`, `habit_tracker.gd`, `move_knowledge.gd`, `profiles.gd` | **In flight** — no AI-vs-AI benchmark in Godot |
| 9 | Progression (XP, mastery, unlocks, upgrades, saves) | **Done, verified** — IndexedDB + fallbacks | `progression/profile.gd`, `mastery.gd`, `upgrades.gd`, `rewards.gd`, `save_store.gd` (+ suites) | **In flight (logic)** — no progression UI |
| 10 | UI screens (title/select/VS/battle/pause/results) | **Done, verified** — full flow mounted | `ui/ui_service.gd`, `title_screen.gd`, `mode_select.gd`, `ui_kit.gd`, `ui_nav.gd`, `roster_repository.gd`, `ui_settings_store.gd`, `ui_screen.gd`; scenes `ui/{hud,touch_overlay}.tscn`, `ui_ext/{remap_panel,round_intro,versus}.tscn` | **In flight** — no select/stage/pause/results/move-list/progression screen |
| 11 | HUD (health/meter/timer/combo/callouts) | **Done, verified** | `ui/hud/*` **12 scripts**: `battle_hud`, `hud_side`, bars, timer, combo, announce, callout, damage layer, special slots, style, test | **In flight** — components + host scene exist; not mounted in `main.tscn` |
| 12 | Stages/arenas (6 selectable) | **Done, verified** — Torii + 5 universe reskins | `scripts/arenas/` **empty**; only `shaders/arena/{sky_cloudsea,theme_fog_volume}.gdshader` | **Not started** |
| 13 | Touch controls | **Done, verified** — multitouch stick, remap/safe-area | `input/touch_source.gd`, `touch_layout.gd`, `input_manager.gd`, `ui/touch_controls.gd`, `scenes/ui/touch_overlay.tscn` | **In flight** — not wired to a running match |
| 14 | Audio (procedural WebAudio) | **Done, verified** | `scripts/audio/` **empty**; `assets/audio/` **empty**; `Battle` emits `&"sfx"` to nobody | **Not started** |
| 15 | VFX (aura, trails, sparks, shockwaves, decals, post) | **Done, verified** | `shaders/` **24** (toon body/outline, aura, afterimage, smear, impact burst/ring/flash, speedlines, shockwave, zone, projectile, decal, particles, arena sky/fog) + `vfx/{vfx_manager,particles,impact,trails,afterimages,layers,screen_fx,arena_fx}.gd` | **In flight** — no aura/zone bodies, decal pool or post stack |
| 16 | Ragdolls + destructible debris (Jolt) | **Done, verified** | `scripts/physics_k/` **empty** | **Not started** |
| 17 | Camera (fight framing, shake, cinematics) | **Done, verified** | `camera/fight_camera.gd`, `camera_modes.gd`, `cinematic_director.gd`, `shot_rig.gd`, `camera_test.gd` | **In flight** — no battle scene to drive it |
| 18 | Rigs/models (bones, outline, palette) | **Done, verified** — `Rig.ts` + `FighterView` | `render/{geo_kit,mesh_bucket,rig_style,skeleton_factory,body_mesh,hair_mesh,weapon_mesh}.gd`; `render_ext/lighting_rig.gd`, `shadow_blob.gd`; `render_universe/*` | **In flight** — no assembled `FighterView`/outline node |
| 19 | Input (keyboard remap/gamepad/buffer) | **Done, verified** | `input/input_source.gd`, `keyboard_source.gd`, `gamepad_source.gd`, `input_manager.gd`, `input_test.gd`; `ui_ext/remap_panel.gd` + scene | **In flight** — not bound to a live match |
| 20 | Training mode | Not in browser foundation | `training/*` **5 scripts** + `scenes/training/training.tscn` (config, dummy, frame-data overlay, hitbox debug) | **Bonus / in flight** — self-contained, not integrated |
| 21 | Debug API + evidence | **Done** — `window.STICKVERSE`, Playwright hooks | `core/debug_api.gd` (root metadata), `tools_evidence/*`, `tools_perf/*`, `docs/QA_GODOT.md`, `docs/EVIDENCE_MANIFEST.md` (build id, 4.8.stable.official.6b1d9928d), `.github/workflows/godot.yml` | **In flight** — tooling landed; evidence manifest has unfilled result blocks |
| 22 | Export (Linux/Web/Android) | **Done** — static `dist/` | `export_presets.cfg` (3 presets), `tools_build/{build_all,build_linux,build_web,build_android}.sh`; `builds/{linux,web}` artifacts exist | **In flight** — artifacts predate current modules and are stale; Android soft-fails (no SDK/JDK/keystore) |
| 23 | Automated tests | **Done** — 190 unit/integration + 17 Playwright | `tests/` **4 topic suites** (`combat_data` 98 checks, `battle` 93, `roster_data`, `save_migration`) + orchestrator `run_tests` + module suites (`core_test`, `camera_test`, `input_test`, `animation_test`, `fighter_test`) | **In flight** — below browser coverage; no E2E equivalent |
| 24 | Attribution / asset provenance | **Done** — `docs/ATTRIBUTION.md` | `assets/textures/*` (5 procedural PNGs via `tools_asset/gen_textures.py`), `assets/fonts/OFL-*.txt` (license texts only) | **Gap** — `docs/ATTRIBUTION_GODOT.md` required by CONTRACTS does not exist; no font binaries |

## 2. Remaining gaps, in dependency order

These are what stop "parity" from being claimed:

1. **No playable match in Godot.** `Battle` + `FighterSim` + `AbilitySystem` +
   `BattleHud` exist, but no scene drives `Battle.tick` with `InputManager`
   frames, and `main.gd` wires only lighting, UI service and roster data.
   `tests/battle_test.gd` proves the rules in isolation (93 checks, logic-only),
   not a running match, replay or frame-script acceptance.
2. **No assembled fighter view.** `render/` has mesh kit, bucket, style and
   skeleton factory, but no `FighterView` node, no outline assembly, no
   `ko`/ragdoll visibility switch. Until it lands the sim is invisible.
3. **No arenas at all** (0 of 6 stages): no ground colliders, torii/shrine,
   destructibles, lanterns or theme reskins — only two arena shaders and
   `vfx/arena_fx.gd` atmosphere.
4. **No audio** (0 scripts, 0 assets). Every `&"sfx"` event is dropped.
5. **No physics/ragdolls** (`scripts/physics_k/` empty): KO bodies, debris,
   kill-plane/NaN guards and the ragdoll half of the KO visibility contract are
   unimplemented and untestable.
6. **Ability system unverified.** `ability_system.gd` ports the 14 effect kinds
   and Battle exposes the `ability_resolver` seam, but there is no dedicated
   suite, no hit-visual confirmation, and ultimate camera timelines are not
   connected to the cinematic director.
7. **No forms layer.** 74 forms are data; there is no aura/appearance swap or
   stat-application path equivalent to the browser `FormLayer`.
8. **VFX partial.** Pools, manager and screen/arena layers landed, but
   aura/zone bodies, decals and a post-processing stack are still missing, so
   several shaders have no owner node.
9. **Menu flow incomplete.** Title + mode select scripts and a `hud.tscn` host
   exist, but character select, stage select, pause, results, move list and
   progression/upgrade panels have no screens; nothing mounts `BattleHud` yet.
10. **Test depth.** 4 discoverable Godot topic suites (plus module suites) vs
    190 browser tests; point-blank-all-25-moves, forms, progression-gate and
    AI-match coverage are still missing on the Godot side. The evidence manifest
    still contains placeholder result blocks.
11. **Repo/legal hygiene.** `godot/export_presets.cfg` and `godot/builds/` are
    gitignored, so a fresh clone cannot export without recreating presets;
    `docs/ATTRIBUTION_GODOT.md` is missing while OFL license texts are
    committed without font binaries.
12. **Platform evidence absent.** No mobile (390×844 / 844×390) screenshots, no
    real-device touch/gamepad run, no recorded perf/soak numbers for the Godot
    build (`tools_perf/` exists, results not captured).

## 3. Definition of parity (suggested gate)

The rebuild can claim parity with the browser foundation when:

- a full menu → select → battle → round end → rematch loop runs in Godot with
  25 fighters, all 325 moves executable, all 74 forms activatable;
- KO produces a ragdoll when physics is present and a visible KO pose when it is
  not, and rematch restores visibility (see `ARCHITECTURE.md` §6);
- CPU-vs-CPU matches land KOs with comparable hit counts to the browser
  benchmark; determinism is proven by replaying a fixed seed and frame script;
- audio fires on `hit`/`block`/`parry`/`ko`, all 6 stages load, touch works at
  both target aspect ratios;
- Linux + Web exports boot from `builds/`, and the evidence manifest carries
  real screenshots, mp4 and `RESULT:` lines.
