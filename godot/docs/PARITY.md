# Parity — browser build vs Godot 4.8 rebuild

What the frozen browser foundation (`../src`) has, what the Godot rebuild
(`godot/`) has today, and what the orchestrator still owes. This table is the
planning artifact: it is deliberately pessimistic.

**Method.** Browser status is taken from the verified foundation closure
(`MEMORY.md`, `ROADMAP.md`, `docs/BALANCE.md`): 25 fighters, 325 moves, 775
clips, 74 forms, 190 unit/integration tests, 17 Playwright specs. Godot status
is taken from **files on disk** at the snapshot below — this doc worker does not
run Godot, so "landed" means "script exists", not "verified in play". Modules
are still landing; re-count before trusting a number.

**Snapshot:** 2026-12-21T08:34Z — 153 `.gd`, 24 `.gdshader`, 9 topic suites in
`godot/tests/`, 25 fighter JSONs (325 moves, 74 forms), 200 generated portraits.
Counts move every wave; treat them as floors.

## 1. System matrix

| # | System | Browser (`src/`) | Godot evidence on disk | Godot status |
| --- | --- | --- | --- | --- |
| 1 | Roster data (25) | **Done, verified** — 25 specs, 0 factory errors | `data/fighters/*.json` **25**, `data/roster_manifest.json`, `combat/move_loader.gd`, `tests/roster_data_test.gd` | **Done (data)** |
| 2 | Move data (325) | **Done, verified** — 8 normals + 4 specials + ultimate each | 325 moves inside the JSONs; `combat/frame_data.gd`, `geometry.gd`, `tests/combat_data_test.gd` (98 checks) | **Done (data)** |
| 3 | Clips (775 procedural) | **Done, verified** — `ClipFactory` | `animation/{pose_library,clip_compiler,animator,ik_secondary,hashing,animation_test}.gd` | **In flight** — compiler landed, no view consumer |
| 4 | Forms (74) | **Done, verified baseline** — stats + aura + one upgraded special; per-form movesets are documented debt (D13) | 74 `forms` entries; `render_ext/form_layer.gd`, `stand_rig.gd` | **In flight** — data + layer exist, no end-to-end form switch proof |
| 5 | Fighter sim | **Done, verified** — `FighterSim.ts` | `fighters/{fighter_sim,fighter_test}.gd`; driven by `Battle` in `tests/fight_test.gd` | **In flight** — logic path tested, no rendered scene |
| 6 | Combat rules (block/parry/guard/combo/hitstop/KO) | **Done, verified** — unit + determinism tests | `combat/{arbiter,battle,geometry}.gd`, `tests/battle_test.gd` (93 checks incl. same-input determinism), `tests/fight_test.gd` (roster→sim→battle→rounds→KO→rematch) | **In flight** — logic integration tested; no rendered battle scene |
| 7 | Abilities (projectiles/zones/teleports/counters/ults) | **Done, verified** — 4 specials + cinematic ultimate per fighter | `abilities/{ability_system,ability_geometry,cinematic_ultimate,abilities_test}.gd`; Battle `ability_resolver` seam; `camera/{cinematic_director,shot_rig}.gd`; `cinematics/` (3) | **In flight** — bodies + suite landed, camera integration unproven |
| 8 | AI (adaptive, habit model, punish) | **Done, verified** — AI-vs-AI lands 36–64 hits with KOs | `ai/{adaptive_ai,habit_tracker,move_knowledge,profiles,ai_test}.gd` | **In flight** — no AI-vs-AI benchmark recorded in Godot |
| 9 | Progression (XP, mastery, unlocks, upgrades, saves) | **Done, verified** — IndexedDB + fallbacks | `progression/{profile,mastery,upgrades,rewards,save_store,progression_test}.gd`, `tests/save_migration_test.gd`, `ui_ext/progression_model.gd` | **In flight (logic)** — screen exists, not proven through main |
| 10 | UI screens (title/select/VS/battle/pause/results) | **Done, verified** — full flow mounted | `ui/{ui_service,title_screen,mode_select,character_select,stage_select,pause,results,settings_screen,progression_screen,…}.gd` + 11 screen `.tscn`; **no move list** | **In flight** — screens landed, no end-to-end mount proof |
| 11 | HUD (health/meter/timer/combo/callouts) | **Done, verified** | `ui/hud/*` **12** (`battle_hud`, `hud_side`, bars, timer, combo, announce, callout, damage layer, slots, `hud_test`) + `scenes/ui/hud.tscn` | **In flight** — components + host scene, not mounted |
| 12 | Stages/arenas (6 selectable) | **Done, verified** — Torii + 5 universe reskins | `scripts/arenas/arena_mesh_util.gd` only (procedural mesh/material helpers); `shaders/arena/*`, `vfx/arena_fx.gd`; `stage_select`/`stage_browser` are UI only | **In flight (bootstrap)** — no stage builders/terrain yet |
| 13 | Touch controls | **Done, verified** — multitouch, remap, safe area | `input/{touch_source,touch_layout,input_manager}.gd`, `ui/touch_controls.gd`, `scenes/ui/touch_overlay.tscn`, `mobile/*` (3), `tests/mobile_test.gd` | **In flight** — profile tested, no device run |
| 14 | Audio (procedural WebAudio) | **Done, verified** | `audio/{audio_engine,audio_attach,music_director,synths}.gd` — engine, event-bus adapter (`hit`/`block`/`parry`/`sfx`/…), adaptive music, synth bank; zero audio assets needed | **In flight** — landed, no audible/mix verification recorded |
| 15 | VFX (aura, trails, sparks, shockwaves, decals, post) | **Done, verified** | `shaders/` **24** + `vfx/` **8** (`vfx_manager`, pooled `particles`, impact, trails, afterimages, layers, screen/arena FX), `tests/vfx_test.gd` | **In flight** — no aura/zone bodies, decals or post stack |
| 16 | Ragdolls + destructible debris (Jolt) | **Done, verified** | `physics_k/{physics_world,ragdoll,debris_system,ragdoll_test}.gd` | **In flight** — module + suite landed, no view/scene integration |
| 17 | Camera (fight framing, shake, cinematics) | **Done, verified** | `camera/{fight_camera,camera_modes,cinematic_director,shot_rig,camera_test}.gd` | **In flight** — no battle scene to drive it |
| 18 | Rigs/models (bones, outline, palette) | **Done, verified** — `Rig.ts` + `FighterView` | `render/` **9** (`rig_builder`, `skeleton_factory`, body/hair/weapon meshes, style, kit, `render_test`), `render_ext/toon_material.gd` | **In flight** — builder + outline exist; no `FighterView` node / scene |
| 19 | Input (keyboard remap/gamepad/buffer) | **Done, verified** | `input/` **7** (+ `input_test`), `ui_ext/remap_panel.gd` + scene | **In flight** — not bound to a live match |
| 20 | Training mode | Not in browser foundation | `training/` **5** + `scenes/training/training.tscn` | **Bonus / in flight** — self-contained, degrades without battle |
| 21 | Replay (deterministic step/rollback debug) | **Done (debug replay/step)** | `core/{replay,state_hash,replay_test}.gd`, `replay_ui/` **6** + browser scene | **In flight** — core + UI landed, integration unproven |
| 22 | Extra modes (ladder, boss rush) | Not in browser foundation | `modes/{ladder,mode_config,run_state,scoring,boss_rush_screen}.gd`, `scenes/modes/boss_rush.tscn` | **Bonus / in flight** |
| 23 | Cinematics (ultimate timelines) | **Done, verified** (template-generated; bespoke choreography is debt) | `cinematics/{timeline_builder,timeline_schema,generate_all}.gd`, `abilities/cinematic_ultimate.gd` | **In flight** — no battle hookup |
| 24 | Mobile layouts (390×844 / 844×390) | **Done, verified** | `mobile/{mobile_profile,orientation_manager,render_budget}.gd`, `tests/mobile_test.gd` | **In flight** — logic only, no screenshots |
| 25 | Debug API + evidence | **Done** — `window.STICKVERSE`, Playwright hooks | `core/debug_api.gd`, `tools_evidence/*`, `tools_perf/*`, `docs/QA_GODOT.md`, `docs/EVIDENCE_MANIFEST.md` (4.8.stable.official.6b1d9928d), `.github/workflows/godot.yml` | **In flight** — manifest result blocks still placeholders |
| 26 | Export (Linux/Web/Android) | **Done** — static `dist/` | `export_presets.cfg` (3 presets), `tools_build/*.sh`; `builds/{linux,web}` exist | **In flight** — artifacts predate current modules (stale); Android soft-fails (no SDK/JDK/keystore) |
| 27 | Automated tests | **Done** — 190 unit/integration + 17 Playwright | `tests/` **9 topic suites** (`battle`, `combat_data`, `fight`, `ko_visibility`, `mobile`, `modes`, `roster_data`, `save_migration`, `vfx`) + module suites (`core`, `camera`, `input`, `animation`, `fighter`, `render`, `ragdoll`, `ai`, `abilities`, `progression`, `replay`, `hud`, `replay_ui`) | **In flight** — no E2E equivalent; module suites run by path only |
| 28 | Attribution / provenance | **Done** — `docs/ATTRIBUTION.md` | 5 procedural textures (`tools_asset/gen_textures.py`), 200 portraits, OFL license texts only | **Gap** — `docs/ATTRIBUTION_GODOT.md` required by CONTRACTS does not exist; no font binaries |

## 2. Remaining gaps, in dependency order

1. **No rendered battle scene / end-to-end loop.** `tests/fight_test.gd` now
   proves the logic chain (roster → FighterSim → Battle → rounds → KO → rematch)
   headlessly, but no scene ticks `Battle` with `InputManager` frames and
   `main.gd` still wires only lighting, UI service and roster data. Mounting the
   fight (sim + views + HUD + camera + VFX + audio + physics) is the biggest blocker.
2. **No `FighterView`.** `RigBuilder` assembles skeleton + meshes + outline and
   exposes `set_visible`, but no view node ties rig, animator, shadow blob and
   form layer to a fighter; the KO visibility suite skips its "real view" layer
   until it lands.
3. **Arenas barely started** (0 of 6 stages built): only
   `arenas/arena_mesh_util.gd` (procedural mesh/material helpers) exists. No
   ground colliders, torii/shrine, lanterns, destructibles or theme reskins, so
   `physics_k` debris has nothing to break.
4. **Audio unverified in play.** Engine, event-bus adapter, music director and
   synth bank landed (`audio/` 4 scripts); nothing records that cues mix
   correctly in a running match, and no audio evidence asset exists.
5. **Physics landed but unintegrated.** `ragdoll_test.gd` is a module contract
   test; no scene proves KO → ragdoll, round reset → rig visible with real view
   and world.
6. **Ability/cinematic integration unproven.** Effect bodies and timeline
   builders exist; `ability_resolver` and the cinematic director are not driven
   by a running battle, so ultimate camera work and hit visuals are unverified.
7. **Forms layer partial.** 74 forms are data and `form_layer`/`stand_rig`
   exist, but no match applies form stats/aura/appearance end to end.
8. **VFX still short.** Manager, pools and screen/arena layers landed, but aura
   bodies, zone visuals, decals and a post-processing stack are missing, so some
   shaders have no owner node.
9. **UI mounted in scripts, not in flow.** Title/mode/select/stage/pause/
   results/settings/progression screens and scenes exist; there is no move-list
   screen and no proof the service walks the full flow from `main.tscn`.
10. **Test depth.** 9 discoverable Godot topic suites (plus module suites) vs
    190 browser tests; point-blank-all-25-moves, forms, progression gates,
    AI-match and mobile E2E coverage are still missing. Evidence manifest still
    contains placeholder result blocks.
11. **Repo/legal hygiene.** `godot/export_presets.cfg` and `godot/builds/` are
    gitignored, so a fresh clone cannot export without recreating presets;
    `docs/ATTRIBUTION_GODOT.md` is missing while OFL license texts are
    committed without font binaries.
12. **Platform evidence absent.** No mobile (390×844 / 844×390) screenshots, no
    real-device touch/gamepad run, no recorded perf/soak numbers for the Godot
    build (`tools_perf/` exists, results not captured).

## 3. Definition of parity (suggested gate)

The rebuild can claim parity with the browser foundation when:

- a full menu → select → battle → round end → rematch loop runs in Godot from
  `main.tscn` with 25 fighters, all 325 moves executable, all 74 forms
  activatable;
- KO produces a ragdoll when physics is present and a visible KO pose when it is
  not, and rematch restores visibility (see `ARCHITECTURE.md` §6);
- CPU-vs-CPU matches land KOs with comparable hit counts to the browser
  benchmark; determinism is proven by replaying a fixed seed and frame script;
- audio fires on `hit`/`block`/`parry`/`ko`, all 6 stages load, touch works at
  both target aspect ratios;
- Linux + Web exports boot from `builds/`, and the evidence manifest carries
  real screenshots, mp4 and `RESULT:` lines.
