# Training Mode (W28)

Self-contained training harness for the Godot 4.8 rebuild. Lives entirely in
`godot/scripts/training/` + `godot/scenes/training/training.tscn`. It consumes
other workers' types through documented seams and degrades to a static demo
when they are absent — it never crashes the half-built project.

## Files

| File | Class | Purpose |
| --- | --- | --- |
| `scripts/training/training_config.gd` | `TrainingConfig` (Resource) | All training options, pure data |
| `scripts/training/training_dummy.gd` | `TrainingDummy` (RefCounted) | Dummy input adapter — presses buttons only |
| `scripts/training/frame_data_overlay.gd` | `FrameDataOverlay` (Control) | Frame timeline bar + live state readout |
| `scripts/training/hitbox_debug.gd` | `HitboxDebug` (Node3D) | ImmediateMesh wireframe boxes |
| `scripts/training/training_scene.gd` | `TrainingScene` (Node3D) | Harness root: world, panel, loop |
| `scenes/training/training.tscn` | — | Root scene; everything else is built in code |

## Features

- **Dummy behaviour**: stand / block all / crouch block / jab only / random AI
  (deterministic `Rng` stream, seed `random_ai_seed`).
- **Infinite health / infinite meter**: enforced by the harness after each
  tick via optional battle hooks (see seams).
- **Hitbox display**: red = active hitbox, green = hurtbox, blue = pushbox;
  spheres or vertical capsules (`radius`, `height`).
- **Frame data readout**: timeline bar (yellow startup, red active, blue
  recovery, tick marks) + numeric damage/hitstun/hitstop/guardDamage/reach/
  hitLevel block, fed by `set_move(move: Dictionary)` using the fighter-JSON
  field names from `CONTRACTS.md`.
- **Slow motion 0.25 / 0.5 / 1.0** — see caveat below.
- **Input display**: per-tick P1 held/pressed bitmask label.
- **Combo counter reset**: never, or after `combo_reset_idle_ticks` idle ticks.

## Time-scale caveat (important)

Slow motion is **presentation only**: it is applied as `Engine.time_scale`,
which stretches real time. It never changes `SimConst.FIXED_HZ` (60), the
fixed step, or tick accumulation — every simulated tick is still an identical
1/60 s integer step, so frame data, hit windows and replays are unaffected.
Do not implement slow-mo by scaling `FIXED_DT` or skipping ticks.

## Input-source contract

`TrainingDummy.tick()` is called exactly once per simulation tick and returns
an immutable SimInput frame `{ "held": int, "pressed": int, "dirX": float,
"dirY": float }` built via `SimInput.make()` with `SimConst.BTN` bits.
`pressed` is the down-edge only. It contains zero combat logic — it only
presses buttons, like any other input device. Human P1 input is sampled once
per tick by `TrainingScene._sample_keyboard_frame()` into the same shape.

## Dependencies (for the orchestrator to wire once they land)

| Owner | Depends on | Seam |
| --- | --- | --- |
| W13 | `class_name CelestialArena` | `ClassDB.class_exists` → `ClassDB.instantiate`; fallback = plane + light |
| W17 | `class_name FightCamera` | same; fallback = static `Camera3D` |
| W6 | `class_name RigBuilder` | `build(fighter_cfg: Dictionary) -> Node3D` (optional) |
| W3 | `res://scripts/combat/battle.gd` | `load()` + `simulate_tick(p1_frame, p2_frame)`; live loop runs only if present |
| W4 | `res://scripts/fighters/fighter_sim.gd` | state Dictionaries via `fighter_state(index)` (read-only) |
| W3/W4 | infinite health/meter | optional battle methods `restore_health(index)`, `restore_meter(index)` |

## Graceful degradation

- Any missing `class_name` → `ClassDB.class_exists` fails → fallback visuals.
- Missing/uninstantiable battle script, or no `simulate_tick` method →
  static demo (fallback floor, two idling capsules, overlay fed with a sample
  move Dictionary).
- Missing state methods → overlay shows `—` placeholders; missing restore
  hooks → infinite-health/meter flags are inert.

## Open items for the orchestrator

1. Add `res://scenes/training/training.tscn` to the build/scene flow.
2. When `battle.gd` lands, confirm the `simulate_tick(p1, p2)` signature (or
   tell W28 the real one) and add `restore_health` / `restore_meter` hooks.
3. When FighterSim exposes box shapes, adapt them into
   `{x, y, z, radius, height}` Dictionaries for `HitboxDebug.update_boxes()`.
4. Combo-counter readout currently counts locally; wire to real
   `combo_hits` state when available.
