# GODOT 4.8 REBUILD — WORKER CONTRACTS

Stickverse: Limit Break — Godot 4.8 rebuild of the verified TypeScript/Three.js
foundation. This file is the binding contract for every worker. The browser
project (`src/`) is frozen as a separate functional version; all new work goes
under `godot/`. Port behavior from the TS sources — do not redesign systems.

## Non-negotiable rules (from AGENTS.md, apply to the Godot build too)

- Deterministic 60 Hz integer-tick combat; renderer/UI/audio never write sim
  state. No `delta`, `Time`, `OS.get_ticks_*` inside sim/AI/ability logic.
- Use `Rng` (`scripts/core/rng.gd`, xorshift128 — exact TS port). No `randi()`,
  `randf()`, `randf_range()` in simulation code. Presentation may use its own
  derived stream.
- Data-driven: fighters load from `godot/data/fighters/*.json` (schema below).
- No ripped/copyrighted assets. Every external asset gets a row in
  `godot/docs/ATTRIBUTION_GODOT.md` (name, author, license, URL, modifications).
  Licenses accepted: MIT/Apache/CC0/CC-BY/OFL. No GPL in shipped code.
- Fan-prototype legal note carries over: character names only, all
  art/audio/code procedural or permissively licensed, no commercial release.
- No unmodified Mixamo/asset-store animation clips. Retarget + modify.
- Quality presets change presentation only (DPR/shadows/particles).
- BUILD-FIRST: build → connect → report. Do not polish prematurely.

## Core APIs already implemented (read before coding)

| File | API |
| --- | --- |
| `scripts/core/rng.gd` | `Rng.new(seed_or_string)`, `next_uint()`, `next()`, `range()`, `int_in()`, `chance()`, `pick()`, `derive(salt)`, `Rng.hash_text()` |
| `scripts/core/event_bus.gd` | Autoload `SvcEvents`: `emit_event(name, payload)`, `subscribe(name, callable) -> unsubscribe`, `Names` class mirrors TS events |
| `scripts/core/sim_constants.gd` | `SimConst.FIXED_HZ`, `SimConst.Arena.*`, `SimConst.Fight.*`, `SimConst.BTN.*` (bits identical to TS) |
| `scripts/core/input_frame.gd` | `SimInput.EMPTY`, `make()`, `is_held()`, `is_pressed()`, `dir_x()`, `forward_held(frame, facing)`, `down_held()` |

Autoloads registered in `project.godot`: `SvcEvents`. Workers needing more
autoloads (e.g. save store) must NOT edit `project.godot` — export a singleton
pattern from your module and note it in your report; the orchestrator wires it.

## Fighter JSON schema (envelope keys fixed; inner fields mirror TS names)

One file per fighter in `godot/data/fighters/<id>.json`, emitted by
`tools/export_roster_godot.mjs` from the real TS specs:

```json
{
  "id": "goku", "universe": "dragonball", "name": "Goku",
  "archetype": "rushdown",
  "stats": { "maxHealth": 1000, "walkSpeed": 3.2, "runSpeed": 6.4,
             "jumpSpeed": 11.5, "airSpeed": 4.2, "weight": 1.0,
             "damageMultiplier": 1.0, "energyRegen": 0.05 },
  "style": { "bulk": 1.0, "hairType": "spiky", "outfit": "gi",
             "weapon": "none",
             "palette": { "primary": "#1a56db", "secondary": "#f59e0b",
                          "accent": "#fbbf24", "skin": "#f3c9a5",
                          "hair": "#231a10", "energy": "#ffcf5c" } },
  "normalSet": { "lightChain": ["<id>_n0","<id>_n1","<id>_n2"], "heavy": "<id>_n3",
                 "forwardHeavy": "<id>_n4", "downHeavy": "<id>_n5",
                 "airLight": "<id>_n6", "airHeavy": "<id>_n7" },
  "specials": ["<id>_s0","<id>_s1","<id>_s2","<id>_s3"],
  "ultimate": "<id>_ult",
  "moves": [ { "id": "<id>_n0", "name": "Jab", "kind": "normal",
    "startup": 5, "active": 4, "recovery": 16, "duration": 25,
    "damage": 30, "reach": 1.1, "hitLevel": "mid",
    "hitOffsetX": 0.8, "hitOffsetY": 1.1, "hitRadius": 0.42,
    "hitstun": 12, "blockstun": 8, "hitstop": 4, "guardDamage": 6,
    "knockback": { "x": 2.2, "y": 0.0 }, "launch": false, "knockdown": false,
    "chains": [ { "target": "<id>_n1", "requiresForward": false,
                  "requiresDown": false } ],
    "energyCost": 0, "cooldownTicks": 0, "airOk": false, "groundOk": true,
    "ability": null, "motion": "jab" } ],
  "forms": [ { "name": "Super Saiyan", "shortName": "SSJ",
    "unlockMastery": 8, "cost": 350,
    "multipliers": { "damage": 1.15, "defense": 1.1, "speed": 1.08 },
    "upgradedSpecial": "<id>_s1", "meterCost": 50, "durationTicks": 1800,
    "aura": "#ffd54a", "vfxTags": ["aura","lightning"],
    "appearance": { "hairColor": "#ffe066", "eyeColor": "#7dd87d",
                    "accent": "#ffe066" } } ],
  "challenge": { "description": "Win 5 matches", "metric": "wins",
                 "target": 5, "rewardXp": 150, "rewardCurrency": 100 },
  "unlockCost": 0
}
```

`ability` (when non-null): `{ "kind": "beam|projectile|rush|barrage|teleport|
slam|zone|counter|grab|stand|clone|buff|meteor|bomb|ultimate",
"element": "...", "damage": 0, "speed": 0, "radius": 0,
"projectileLife": 0, "zoneRadius": 0, "zoneDelay": 0,
"teleportDistance": 0, "color": "#...", "accent": "#...", "hits": 0,
"variant": 0 }`.

## Module ownership map (wave 1 — disjoint, no overlap)

| Worker | Owns | Ports from |
| --- | --- | --- |
| W1 core-loop | `godot/scripts/core/{fixed_step,settings,debug_api,math_util}.gd` | `src/core/{Loop,Settings,math}.ts`, debug API |
| W2 combat-data | `godot/scripts/combat/{geometry,frame_data,move_loader}.gd` | `src/combat/{geometry,frame data types}.ts` |
| W3 combat-arbiter | `godot/scripts/combat/{arbiter,battle}.gd` | `src/combat/{CombatArbiter,Battle}.ts` |
| W4 fighter-sim | `godot/scripts/fighters/fighter_sim.gd` | `src/fighters/FighterSim.ts` |
| W5 data-export | `tools/export_roster_godot.mjs`, `godot/data/fighters/*.json` | `src/fighters/roster/**` (emits schema above) |
| W6 rig-models | `godot/scripts/render/*.gd` | `src/fighters/Rig.ts` + NEW refined silhouettes |
| W7 animation | `godot/scripts/animation/*.gd` | `src/animation/**`, `src/fighters/roster/{PoseLibrary,ClipFactory}.ts` |
| W8 vfx | `godot/shaders/*.gdshader`, `godot/scripts/vfx/*.gd` | `src/vfx/**` |
| W9 ai | `godot/scripts/ai/*.gd` | `src/ai/**` |
| W10 ui | `godot/scripts/ui/*.gd`, `godot/scenes/ui/*.tscn` | `src/ui/UI.ts` |
| W11 hud | `godot/scripts/ui/hud/*.gd` | `src/ui/Hud.ts` |
| W12 progression | `godot/scripts/progression/*.gd` | `src/progression/**` |
| W13 arenas | `godot/scripts/arenas/**` | `src/arenas/**` |
| W14 audio | `godot/scripts/audio/*.gd` | `src/audio/**` |
| W15 input-touch | `godot/scripts/input/*.gd`, `godot/scenes/ui/touch_overlay.tscn` | `src/input/**`, `src/ui/TouchControls.ts` |
| W16 abilities | `godot/scripts/abilities/*.gd` | `src/abilities/**` |
| W17 camera-cine | `godot/scripts/camera/*.gd` | `src/camera/**` |
| W18 physics-ragdoll | `godot/scripts/physics_k/*.gd` | `src/physics/**` (Jolt = Godot 4.8 default) |
| W19 repo-eval-A | `godot/docs/REPO_EVAL.md` §A, `godot/third_party/` | fighting/rigging/destruction repos (list in report) |
| W20 repo-eval-B | `godot/docs/REPO_EVAL.md` §B, `godot/docs/PLUGIN_VERDICTS.md` | presentation/audio/tools repos |
| W21 asset-pipeline | `godot/assets/`, `godot/tools_asset/*.gd|*.sh`, attribution rows | Quaternius/Kenney/Poly Haven/ambientCG/OGA/Freesound-eligible CC0 |
| W22 evidence-mcp | `godot/tools_evidence/**`, `godot/tests/**` | screenshots (`xvfb-run`), recordings (`--write-movie` + FFmpeg), godot-mcp setup |

Orchestrator owns: `project.godot`, `CONTRACTS.md`, `scenes/main.tscn`,
`scripts/main.gd`, `.gitignore`, integration commits, `MEMORY.md`.

## Shared conventions

- Typed GDScript (`func f(x: int) -> void`), `class_name` only with a unique
  module prefix; prefer `const` + `preload` inside your module.
- Scenes as text `.tscn`; scripts referenced with `res://` paths.
- Bone names (rig contract): `hips, spine, chest, neck, head, shoulder_l/r,
  upperarm_l/r, lowerarm_l/r, hand_l/r, thigh_l/r, shin_l/r, foot_l/r`,
  plus `hair_1..hair_4`, `sash_1..sash_2`, `weapon_l/r` (secondary motion).
- FighterSim public state keys (HUD/AI/views read these):
  `x, y, z, vx, vy, vz, facing, state, state_age, move_id, move_tick,
  health, max_health, meter, energy, combo_hits, airborne, grounded,
  crouching, blocking, transform_ticks_left, form_index, hitstun_ticks,
  knockdown_ticks, invuln_ticks, rounds_won`.
- Sim state names (string): `idle, walk, run, crouch, jump, air, dash, attack,
  hitstun, launched, knockdown, block, charge, transform, ko, intro, win`.
- Event payloads: mirror the TS payloads (`hit`: `{"damage","x","y","z",
  "impact","attacker","defender","blocked","parried","move_id"}` etc.) —
  check `src/core/Events.ts` emit sites before inventing keys.
- KO/ragdoll rule (the corrected TS behavior): the rig hides ONLY when a
  ragdoll actually spawns; leaving the `ko` state restores visibility.
- Every script parses under Godot 4.8 (`no `@tool` unless approved).
  Do NOT run the editor/import — the orchestrator runs the import pass.
- Do NOT run git. Do NOT edit files outside your ownership. Report in the
  given format when done.
