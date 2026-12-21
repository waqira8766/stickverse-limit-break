# Architecture — Godot 4.8 rebuild

How the rebuild is layered, which module owns what, and exactly what happens in
one combat tick. Companion to [`../CONTRACTS.md`](../CONTRACTS.md) (binding
rules) and [`PARITY.md`](PARITY.md) (what exists vs the browser build).

> Snapshot 2026-12-21T08:25Z (128 `.gd`, 24 `.gdshader`, and still climbing).
> Layers marked **landed** exist as files; layers marked **in flight** are
> partial; **absent** means no implementation yet. File presence is not runtime
> acceptance — the orchestrator wires and verifies. Counts move every wave.

## 1. The two halves

The rebuild keeps the browser build's hard split: a deterministic simulation
that never sees a frame delta, and a presentation layer that only reads sim
state and listens to events.

```
┌──────────────────────────── PRESENTATION (reads only) ───────────────────────────┐
│  InputManager ─► HUD ─► VFX ─► Audio ─► FightCamera ─► Arena ─► Rig/Animator     │
│        ▲              ▲        ▲         ▲                  ▲                    │
│        │ sample_tick  │        │         │                  │                    │
│        │              └────────┴─────────┴──── SvcEvents ───┘                    │
└────────┼─────────────────────────────────────────────────────────────────────────┘
         │ per-tick SimInput frame (immutable Dictionary)
┌────────▼──────────────────────── SIMULATION (deterministic, 60 Hz) ───────────────┐
│  Battle.tick(p1_frame, p2_frame)                                                 │
│    ├─ phase: intro → fight → roundEnd → matchEnd                                 │
│    ├─ FighterSim.simulate(opponent, ctx)   (integer state machine)               │
│    ├─ CombatArbiter (pure hit resolution: geometry + frame data)                 │
│    ├─ projectiles / zones via ability_resolver seam (W16)                        │
│    ├─ pushbox separation, timer, hitstop, KO detection                           │
│    └─ event queue → injected event bus                                           │
│  Rng (xorshift128) is the only randomness; no Time/OS/delta/randf in this half.   │
└──────────────────────────────────────────────────────────────────────────────────┘
```

The renderer interpolates between the last two sim states with
`FixedStep.alpha()`; it must never write a fighter, battle or ability field.

## 2. Deterministic core

| Concern | Implementation | Contract |
| --- | --- | --- |
| Clock | `scripts/core/fixed_step.gd` (`FixedStep`) | `accumulate(delta)` + `advance()` return an **integer** tick count at `SimConst.FIXED_HZ = 60`; body never receives float `dt` |
| Catch-up | `MAX_STEPS_PER_FRAME = 4`, `MAX_FRAME_DELTA = 0.1` | Caps mobile hitches and tab-restore backlogs so combat cannot fast-forward unreadably |
| Slow motion | `set_slow_motion(scale, ticks)` scales **accumulation only** | Stretches real time; never changes FIXED_HZ or tick arithmetic (training mode relies on this) |
| Randomness | `scripts/core/rng.gd` (`Rng`) | xorshift128, exact TS port with explicit `& 0xffffffff` wraps; `derive(salt)` forks per subsystem; `hash_text()` for stable per-string seeds |
| Constants | `scripts/core/sim_constants.gd` (`SimConst`) | `FIXED_HZ`, `Arena.*`, `Fight.*`, `BTN.*` bit layout identical to TS |
| Input | `scripts/core/input_frame.gd` (`SimInput`) | Immutable `{held, pressed, dirX, dirY}` built once per tick; `BTN` bits identical to TS |
| Events | `scripts/core/event_bus.gd` (autoload `SvcEvents`) | `emit_event(name, payload)`, `subscribe(name, callable) -> unsubscribe`; `Names` mirrors `src/core/Events.ts`; handlers may (un)subscribe during dispatch (listener array snapshotted) |
| Combat math | `scripts/combat/geometry.gd`, `frame_data.gd`, `arbiter.gd` | Pure static math; arbiter returns result Dictionaries and never writes fighter state |
| Match driver | `scripts/combat/battle.gd` (`Battle`) | Owns phase machine, round timer, hitstop, pushbox, KO and the event stream; fighters are plain state Dictionaries keyed exactly as in CONTRACTS |
| Fighter | `scripts/fighters/fighter_sim.gd` (`FighterSim`) | Integer-tick state machine; `state` Dictionary is the single source of truth, typed accessors are views over it |

`Battle` is bus-agnostic: it accepts an injected event bus and only calls
`emit_event` if the object exposes it (tests pass a recorder, the game passes
`SvcEvents`). `Battle.tick` takes an `is_cpu` flag but deliberately ignores it —
CPU input traverses the identical frame path (D9).

### Determinism hazards specific to Godot

Forbidden inside `scripts/{core,combat,fighters,ai,abilities}` simulation paths
and anything they call:

- `delta`, `Time.get_ticks_*`, `OS.get_ticks_*`, `Engine.time_scale` reads,
  `performance.now` equivalents, `await`/timers.
- `randi()`, `randf()`, `randf_range()`, `Array.shuffle()` without an `Rng`.
- Branching on quality preset, window size, gamepad type, audio state, or
  whether the input source is human or CPU.
- Float accumulation that depends on frame count; state advances by integer
  ticks only. Geometry still uses floats, but identical inputs must produce
  identical floats (no `delta`-scaled terms).

Presentation may read any of these freely; it may only *write* presentation
nodes (camera, lights, particles, controls, audio, animation sampling).

## 3. Presentation layer

| Concern | Files (snapshot) | Notes |
| --- | --- | --- |
| Rigs | `scripts/render/{geo_kit,mesh_bucket,rig_style,skeleton_factory,body_mesh,hair_mesh,weapon_mesh}.gd`, `render_universe/*` | Procedural bone-local meshes; bone names fixed by CONTRACTS (`hips … foot_l/r`, `hair_1..4`, `sash_1..2`, `weapon_l/r`). No `FighterView` assembly yet (**in flight**) |
| Lighting | `render_ext/lighting_rig.gd`, `shadow_blob.gd` | 3 lights max, only key casts shadows (GL Compatibility cost) |
| Animation | `scripts/animation/{pose_library,clip_compiler,animator,ik_secondary,hashing}.gd` | Pose templates → compiled clips, sampled per tick; secondary IK for hair/sash |
| VFX | `scripts/vfx/{vfx_manager,particles,impact,trails,afterimages,layers,screen_fx,arena_fx}.gd` + `shaders/` (24) | Pooled `GPUParticles3D` emitters, screen overlay layer, arena atmosphere; aura/zone/decal bodies and post stack still **in flight** |
| Abilities | `scripts/abilities/{ability_system,ability_geometry}.gd` | Authoritative projectile/zone/teleport/counter/grab/ultimate effects driven by integer move ticks; Battle calls it through `ability_resolver` (**landed, no dedicated suite**) |
| Camera | `scripts/camera/{fight_camera,camera_modes,cinematic_director,shot_rig}.gd` | `FightCamera` ticks once per sim tick with fixed step, never reads sim state |
| Audio | `scripts/audio/` — **absent** | Procedural WebAudio port outstanding; `assets/audio/` empty |
| HUD | `scripts/ui/hud/*` (12) | `battle_hud` broadcast layer + side lanes, health/meter bars, timer, combo, announce, callout, damage numbers, special slots; draws procedurally, no textures |
| Menus | `scripts/ui/{ui_service,title_screen,mode_select,touch_controls,…}` + `ui_ext/*` | Screen scripts exist; only `hud`, `touch_overlay`, `remap_panel`, `round_intro`, `versus` have `.tscn` |
| Arena | `scripts/arenas/` — **absent** | Only `shaders/arena/{sky_cloudsea,theme_fog_volume}.gdshader` exist |
| Physics/ragdoll | `scripts/physics_k/` — **absent** | Jolt is Godot's default 3D physics; debris/ragdoll port not started |

Quality presets (`scripts/core/settings.gd`) may only change DPR, shadows,
bloom, outlines, particle budget and post FX — never sim behavior.

## 4. Module ownership (from CONTRACTS.md)

Ownership is by file, deliberately disjoint. Current presence in parentheses.

| Worker | Owns | Ports from |
| --- | --- | --- |
| W1 core-loop | `core/{fixed_step,settings,debug_api,math_util}.gd` (landed) | `src/core/{Loop,Settings,math}.ts`, debug API |
| W2 combat-data | `combat/{geometry,frame_data,move_loader}.gd` (landed) | `src/combat/geometry.ts`, move types |
| W3 combat-arbiter | `combat/{arbiter,battle}.gd` (landed) | `src/combat/{CombatArbiter,Battle}.ts` |
| W4 fighter-sim | `fighters/fighter_sim.gd` (landed) | `src/fighters/FighterSim.ts` |
| W5 data-export | `tools/export_roster_godot.mjs`, `data/fighters/*.json` (landed: 25/325/74) | `src/fighters/roster/**` |
| W6 rig-models | `scripts/render/*.gd` (partial: kit/factory, no view) | `src/fighters/Rig.ts` + new silhouettes |
| W7 animation | `scripts/animation/*.gd` (landed core) | `src/animation/**`, `PoseLibrary/ClipFactory` |
| W8 vfx | `shaders/*.gdshader`, `scripts/vfx/*.gd` (landed: manager, pools, impact, trails, afterimages, screen/arena FX) | `src/vfx/**` |
| W9 ai | `scripts/ai/*.gd` (landed) | `src/ai/**` |
| W10 ui | `scripts/ui/*.gd`, `scenes/ui/*.tscn` (partial: title/mode scripts, hud + touch scenes) | `src/ui/UI.ts` |
| W11 hud | `scripts/ui/hud/*.gd` (landed: `battle_hud`, side lanes, components) | `src/ui/Hud.ts` |
| W12 progression | `scripts/progression/*.gd` (landed) | `src/progression/**` |
| W13 arenas | `scripts/arenas/**` (**absent**) | `src/arenas/**` |
| W14 audio | `scripts/audio/*.gd` (**absent**) | `src/audio/**` |
| W15 input-touch | `scripts/input/*.gd`, `scenes/ui/touch_overlay.tscn` (landed) | `src/input/**`, `TouchControls.ts` |
| W16 abilities | `scripts/abilities/*.gd` (landed: `ability_system` + geometry; no suite) | `src/abilities/**` |
| W17 camera-cine | `scripts/camera/*.gd` (landed) | `src/camera/**` |
| W18 physics-ragdoll | `scripts/physics_k/*.gd` (**absent**) | `src/physics/**` (Jolt) |
| W19–W21 | `docs/REPO_EVAL.md`, `third_party/`, `assets/`, `tools_asset/` | evaluation + CC0 assets |
| W22 evidence | `tools_evidence/**`, `tests/**` | screenshots, recordings, MCP |
| **Orchestrator** | `project.godot`, `CONTRACTS.md`, `scenes/main.tscn`, `scripts/main.gd`, `.gitignore`, integration, `MEMORY.md` | — |

Workers must not edit outside their row; the orchestrator wires their nodes into
`main.gd` after each wave.

## 5. Data flow for one combat tick

```
 render frame N
   │  FixedStep.accumulate(delta)          (only place wall time is allowed)
   ▼
 integer ticks to run  ──────────────────────────────────────────────┐
   │  for each tick:                                                │
   │    InputManager.sample_tick()                                  │
   │       keyboards/gamepad/touch → RawInput {held,latch,dirX,dirY}│
   │       merge + remap + 9-tick buffer → SimInput.make(...)       │
   │                    │                                           │
   │                    ▼                                           │
   │    Battle.tick(p1_frame, p2_frame)                             │
   │      1. phase gate (intro / fight / roundEnd / matchEnd)       │
   │      2. FighterSim.simulate(opponent, ctx) per fighter         │
   │           state machine: idle/walk/attack/hitstun/ko/…         │
   │      3. CombatArbiter.resolve(...) for active hitboxes         │
   │           pure: geometry overlap → damage/block/parry/scaling  │
   │           returns result Dictionary (Battle applies it)        │
   │      4. apply results: health, meter, hitstop, knockback,      │
   │         guard, combo counter, round timer                      │
   │      5. queue fighter events, then emit global events          │
   │           SvcEvents.emit_event(&"hit", payload) …              │
   └────────────────────────────────────────────────────────────────┘
                          │
        ┌─────────────────┼──────────────────┬───────────────┐
        ▼                 ▼                  ▼               ▼
   HUD labels      FightCamera         VFX layers       Audio (absent)
   combo/damage    shake/framing       sparks/trails    SFX hooks
                          │
                          ▼
                rig/animator reads state + alpha() to pose next render frame
```

Rules embedded in that flow:

- The frame is sampled **once** per tick and never re-sampled mid-tick.
- The arbiter is pure; only `Battle` mutates fighter state.
- `hitstop` pauses fighter/attack/projectile ticks but not VFX, camera or UI.
- Consumers receive events; they do not pull sim internals. Where a consumer
  needs continuous values (camera, rig), it reads the state Dictionary, never
  writes it.
- `Rng` streams are forked per subsystem (visual/AI variation) so one extra
  particle roll cannot shift combat outcomes.

## 6. KO and ragdoll visibility contract

The corrected browser behavior (a KO must never leave an invisible body) is a
hard requirement for the rebuild:

1. A fighter's animated rig is **visible by default** and is not hidden by
   state changes. `ko` is a pose/state, not a visibility flag.
2. When `Battle` enters the KO path it emits the KO/round-end events. If a
   ragdoll is spawned, the rig is hidden **only in the same operation that
   successfully attaches the ragdoll** — hide must be derived from "ragdoll
   active", never from `state == "ko"`.
3. If ragdoll spawn fails or physics is unavailable, the rig stays visible and
   plays the authored KO pose. A missing physics module must not produce an
   empty stage (`shadow_blob.gd` already documents the "hidden fighter looks
   dead" lesson).
4. Leaving `ko` (round reset, rematch, training reset) **restores rig
   visibility unconditionally** and detaches/queues-free the ragdoll body.
5. Presentation-only shadow blobs are additive and must never gate the rig's
   visibility.

Status: **contract specified, not implemented** — `scripts/physics_k/` is
absent and there is no `FighterView` yet, so neither side of the rule exists.
This is the acceptance test for W6 + W18: KO → ragdoll visible; reset → rig
visible; physics disabled → rig visible in KO pose.

## 7. Scenes and boot

- `scenes/main.tscn` — orchestrator-owned host: `WorldEnvironment` +
  `DirectionalLight3D` + `DebugLabel` + `scripts/main.gd` (bus log, LightingRig,
  UiService, roster load, all behind availability checks).
- `scenes/training/training.tscn` — self-contained training harness; degrades
  to a static demo when battle classes are missing.
- `scenes/ui/{hud,touch_overlay}.tscn`, `scenes/ui_ext/{remap_panel,round_intro,versus}.tscn`
  — overlay/HUD scenes; the remaining menu screens exist only as scripts so far.

`main.gd` must stay a thin wiring layer (< ~150 lines per AGENTS.md); screens
and systems are expected to own their own nodes.
