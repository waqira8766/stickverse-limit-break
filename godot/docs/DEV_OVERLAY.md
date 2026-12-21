# DEV_OVERLAY — unified in-game developer overlay

F3 debug surface for diagnosing "why does the fight look wrong" without leaving
the game. Presentation only: it reads `Battle` / `FighterSim` state Dictionaries
and `SvcEvents`, and never writes sim state. Works with a null battle (menus)
and costs nothing while hidden.

## Files (all owned by the dev-overlay worker)

| File | Role |
| --- | --- |
| `scripts/dev/dev_overlay.gd` | `DevOverlay` (CanvasLayer, layer 90): wiring, snapshot, event ring, wireframes, panel text |
| `scripts/dev/dev_panel.gd` | `DevPanel` (Control): procedural two-column text drawing |
| `scripts/dev/dev_probe.gd` | `DevProbe` (Node3D): minimal real-fight world (Battle + 2 FighterSims + stage) for manual and test use |
| `scenes/dev/dev_overlay.tscn` | Bare overlay instance (drop into any scene) |
| `scenes/dev/dev_probe.tscn` | Probe scene: `godot scenes/dev/dev_probe.tscn` |
| `tests/dev_overlay_test.gd` | Headless suite: `godot --headless -s tests/dev_overlay_test.gd` |

## Keybinds

| Key | Action |
| --- | --- |
| `F3` | Toggle the whole overlay |
| `F4` | Toggle hitbox/hurtbox/pushbox wireframes (independent; applies while overlay visible) |

## Panels

- **Sim truth** — tick, phase, round, hitstop; per fighter: state, move id,
  move tick, startup/active/recovery (from the move dict), health/meter, form
  index + transformed, invuln/hitstun/blockstun/knockdown, xyz,
  GROUND/AIR, facing, combo hits.
- **Frame data timeline** — reuses `FrameDataOverlay` (yellow startup, red
  active, blue recovery + numeric block). Fed P1's live move dict and both
  fighter state dicts each frame.
- **Wireframes** — reuses `HitboxDebug`: red active hit spheres
  (`CombatArbiter.active_hits` + `attack_sphere`), green hurtboxes
  (`hurtboxes_for`), blue pushbox capsules (radius `PUSH_MIN_GAP / 2`).
- **Perf** — fps, smoothed frame ms, draw calls, object count
  (`RenderingServer.get_rendering_info`).
- **Event log** — last 12 `SvcEvents` (ring buffer) with `key=value` payload
  summaries, stamped with the sim tick.
- **Determinism** — `StateHash.hash_battle` over a clean contract-key slice of
  both fighter states + tick/phase/round, recomputed once per sim tick
  (`%016X`).
- **Input** — per player, held/pressed BTN bits as readable names.

## Layout

Wide viewports (≥ 780 px, e.g. 1280×720): two text columns + timeline top-right.
Portrait (390×844): timeline on top, single stacked column below it. All
drawing is procedural (fallback font, no textures/labels).

## Wiring a host scene

```gdscript
overlay.set_battle(battle)      # or null — degrades to "NO BATTLE (menu)"
overlay.set_box_parent(world)   # optional: put wireframes in the 3D fight world
# once per rendered frame:
overlay.update_frame()
```

`update_frame()` early-returns while hidden; hiding also clears wireframes and
hides the timeline, so hidden cost is one `if`. `setup()` is idempotent and
public because `-s` headless runs defer `_ready`.

## Event feed

The overlay auto-subscribes to the `SvcEvents` autoload (`dispatched` signal)
when present; in `-s` runs it is absent and tests call
`overlay.record_event(name, payload)` directly instead. Entries are capped at
12 (newest kept).

## Extension notes

- New panel lines: extend `_lines_left` / `_lines_right` in `dev_overlay.gd`
  and, if new data is needed, `_collect()` / `_fighter_row()`. Keep reads
  tolerant (`get` with fallbacks) — missing keys must degrade, never error.
- New keybinds: `_unhandled_key_input` (F-keys), one branch per key.
- More read-only tools (replay scrub, AI intent): add a snapshot key in
  `_collect()`; `snapshot()` is the machine-readable truth source for tests.
- Do not write sim state, read wall-clock in sim, or edit `hitbox_debug.gd` /
  `frame_data_overlay.gd` to accommodate the overlay (consume only — see
  `set_box_parent` for the mesh-detach workaround for their `_enter_tree`).

## Test result (last run)

```
godot --headless -s tests/dev_overlay_test.gd  →  RESULT: 32/32 passed, exit 0
```
Covers: null/matchless battle no-crash, 180 real sim ticks with overlay tick
tracking + attack observation, hash stability/advance, ring cap, input table,
both layouts, and 20 toggles without child-node leaks.
