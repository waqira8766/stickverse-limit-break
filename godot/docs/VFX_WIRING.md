# VFX Wiring — VfxManager integration (W8/F4)

`VfxManager` (`scripts/vfx/vfx_manager.gd`) is **self-driving**: it subscribes to
the `SvcEvents` bus itself in `_ready()`, and its `auto_wire` pass (default on)
ticks itself once per render frame. A scene that spawns it and never calls
anything still gets live VFX — the original "spawned but dead" symptom is fixed
inside the manager, not by scene-side plumbing.

## The exact 4-line integration

FightScene already spawns the manager into `World/Fx` and never ticks it. That
path now works with **zero** scene changes, because auto-wire discovers a
sibling `MatchController` and reads its two documented properties (`battle`,
`views`). The explicit, recommended integration is 4 lines in
`FightScene.start_match()`, right after `controller.start_match(merged)`
(battle + view records exist only from that point on; calling `attach()`
earlier is harmless — a null battle just falls back to the discovery path):

```gdscript
var vfx: Variant = _fx_root.get_node_or_null(^"VfxManager")  # 1. the spawned manager
if vfx != null:
	vfx.attach(controller.battle, controller.views)           # 2. battle + view records
# 3. nothing else — auto_wire calls vfx.update(delta) every frame
# 4. on scene exit: vfx.shutdown()  (unsubscribes + frees pools)
```

### What `attach()` accepts (duck-typed, no FightScene internals)

- `battle`: the `Battle` object (RefCounted/Node exposing `fighters`,
  `projectiles`, `zones`) **or** a plain Dictionary with the same keys.
- `views`: an Array of FightScene view records (Dictionaries with
  `node`/`skeleton`/`spec`) or rig objects. Dictionary records are keyed by
  node+skeleton instance ids, so a rematch rebuild re-binds bones but an
  unchanged roster does not.
- `update(dt)` (1-arg) resolves sims from `battle.fighters`; the explicit
  `update(dt, sims, battle)` form still exists and wins over the auto pass in
  the same frame.

## Event → effect table

All handlers are presentation-only and read payloads via `x`/`x_y_z` fallbacks;
unknown/modded `vfx` kinds still get a readable accent, never silence.

| Bus event | Payload keys read | Effects fired |
| --- | --- | --- |
| `hit` | `damage`, `point`(or `x/y/z`), `impact`, `critical`, `combo`, `attackerId`, `attackerSide`, `facing` | spark+ember bursts (+ink smoke when heavy), vertical + ground shockwave rings, 1–2 smear arcs, ground decal on low hits, combo accent every 4th hit, screen impact pulse, attacker aura pulse |
| `block` | `damage`, `point`, `facing` | small spark/ember burst, screen pulse |
| `parry` | `point`, `facing` | white impact burst, white ring, screen pulse |
| `transform` | `side`, `fighterId` | aura pulse 1.15, burst, ground ring, ×2 afterimages, screen domain pulse + impact pulse |
| `ultimateStart` | `side`, `fighterId` | aura pulse 1.5, big burst, ground ring, screen domain lock |
| `ultimateEnd` | — | screen domain cleared |
| `combo` | `hits`, `side` | combo accent every 4th hit |
| `shake` | `strength` | ink dust at fighter feet, ring at last impact when `strength > 1.1` |
| `impactFrame` | `strength` | white ring + sparks at the last impact point |
| `vfx` | `kind`, `x/y/z`, `color`, `scale`, `side`, `dirX` | kind dispatch, below |

### `vfx` kind dispatch

- `jump_puff`, `wakeup` → ink puff · `jump_ring` → ring
- `dash_burst`, `air_dash` → burst + smear · `dive_trail`, `flurry_swing` → smear + sparks
- `land_dust`, `ground_dust` → ink + ground ring (+ decal on land)
- `transform_ring` → ground ring + vertical ring · `charge_wisp` → embers
- `guard_break` → burst · `ko_burst`, `ground_impact` → heavy burst + rings + decal + screen pulse
- `afterimage` → N afterimages · `teleport_streak`, `behind_teleport`, `rift_enter`, `rift_exit` → ring + burst + afterimage
- `projectile_spawn`, `void_orb_spawn` → ring (+ ink) · `solar_fire` → burst + smear
- `void_zone_open` → ground ring + decal · `void_zone_burst` → burst + rings + pulse
- `launch_pillar` → ground ring + embers · `barrier_form` → double rings
- `projectile_clash` → white burst + ring · `rush_aura` → aura pulse + embers
- Pattern matches: `*_projectile_spawn`, `*_zone_open`, `*_ground_impact`,
  `*_launch`, `*_teleport`, `*_barrier`, `*_buff`, `*_grab`,
  `*_rush_hit|*_barrage_hit|*_stand_hit|*_clone_hit`, `void_*`,
  `domain_*|black_hole_*`, `ultimate_*`
- **Ignored by design** (typed events above own them — rendering both would
  double every exchange): `hit_spark`, `counter_hit`, `block_spark`,
  `parry_flash`, `counter_reflect`, `solar_hit`, `void_hit`,
  `energy_projectile_hit`, `ultimate_hit`, `ultimate_finish`, `void_finish`,
  `cinematic_enter`, `transform_burst`.

### Per-frame (auto) effects — driven from sim state, no events needed

Aura quads (meter/transform/charge/cinematic intensity, form tags →
wings/orbit/crackle), hand/foot ribbon trails during attack/dash, auto
afterimages during dash/cinematic, projectile + zone mirrors from
`battle.projectiles`/`battle.zones`.

## Determinism & ownership

- Visual variation uses `Rng` streams derived from the manager seed — never
  `randi()`/`randf()`. Hitstop does not pause these timers (same as the TS
  director).
- The manager never writes simulation state; it duck-reads `battle`/`views`
  only. Quality presets change caps/scale only (`set_quality("low..ultra")`).

## Verification (run from `godot/`)

```bash
godot --headless --import                                  # parse/import pass
godot --headless -s tests/vfx_wire_test.gd                 # 24/24 wiring + leak checks
godot --headless -s tests/vfx_test.gd                      # 21/21 pool/budget suite
xvfb-run -a godot --path . -s <render probe>               # real GL frame of a forced hit
```

`tests/vfx_wire_test.gd` proves: bus self-subscription, `attach()` with stub
battle/view Dictionaries (contract-bone Skeleton3D), auto-wire ticking with no
scene calls, every typed event reaching its pool, and 100 spawn/despawn
cycles leaving the child count bounded with all pools emptying naturally.
