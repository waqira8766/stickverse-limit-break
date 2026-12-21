# MODES — Boss Rush / Arcade ladder layer

Owner: W59 (game-mode worker). Files: `godot/scripts/modes/*.gd`,
`godot/scenes/modes/boss_rush.tscn`, this doc. The mode layer **configures**
the fight scene (`scripts/fight/`, W45), UI (W10b), progression (W12) and AI
(W9) through the seams below — it never edits or reaches into them, and it
degrades gracefully when they are absent (empty manifest → empty ladder;
missing result keys → worst-case defaults).

## Modes

| mode_id | ladder | lives | health restore | meter carry | notes |
| --- | --- | --- | --- | --- | --- |
| `arcade` | 25 fights: the 5 starter universes in manifest order | 3 | +40% | 50% of meter | each universe block ends on its boss |
| `boss_rush` | 25 fights: all fighters by ascending `unlockCost` | 2 | +25% | 35% of meter | most expensive fighter = final boss |
| `survival` | endless, escalating every 5 fights | 1 | +15% | 50% of meter | every 5th fight is a boss |
| `training` | 1 sparring fight | n/a | 100% | full meter | ignores lives |

## Ladder ordering rules (`ladder.gd`)

- Source of truth: `godot/data/roster_manifest.json` (`fighters[]` has `id`,
  `universe`, `unlockCost`; `starters[]` orders universes for arcade).
- Deterministic comparator everywhere: ascending `unlockCost`, tie-break
  ascending `id`. Godot's `sort_custom` is stable and the comparator fully
  orders, so identical data always yields an identical ladder.
- **arcade**: for each starter id (in `starters` order), take its universe;
  within the universe sort by the comparator; the last entry of the block is
  that universe's boss (`is_boss`). Duplicate universes are skipped.
- **boss_rush**: single sorted list of all 25; last entry is the final boss.
- **survival**: base cycle = sorted list; `next_opponent(i)` wraps with
  `i % 25`; `is_boss(i)` = `(i + 1) % 5 == 0`; `total()` returns `0`
  (endless — the screen shows "DEPTH n").
- API: `Ladder.build(mode_id, manifest)` / `build_from_files(mode_id)`,
  `next_opponent(index) -> Dictionary`, `total()`, `difficulty_for(index, cfg)`,
  `is_boss(index, id)`, `stage_for(universe)` (maps `data/stages.json`
  universe → stage id, fallback `celestial-torii`).

Difficulty ramp (`difficulty_for`): `difficulty_start + difficulty_ramp × index`
clamped to `difficulty_max`; survival steps by `survival_escalation_step` per
block of 5 fights instead of linearly.

## Scoring table (`scoring.gd`, all deterministic)

| event | points |
| --- | --- |
| win | 1000 |
| perfect win (health ≥ 99.999%) | +500 |
| time bonus | up to 500, linear in remaining seconds of the 99 s clock (`remaining_ticks / 5940 × 500`) |
| no ultimate used | +250 |
| combo bonus | `max_combo × 10` |

Ranks (per fight and per run, combo excluded for stability) as a fraction of
the ideal 2250/fight: **S ≥ 0.90, A ≥ 0.70, B ≥ 0.50, else C**.
`Scoring.fight_score(cfg, result) -> breakdown`,
`Scoring.results_summary(cfg, run) -> results-screen Dictionary`
(`score, rank, fights_won/fought, max_combo, reached_index, victory`).

## Fight result contract (fight scene → `RunState.record_result`)

```json
{ "won": true, "health_pct": 62.5, "elapsed_ticks": 4100,
  "used_ultimate": false, "max_combo": 7 }
```

Missing keys degrade: `won=false`, `health_pct=0`, full clock elapsed,
`used_ultimate=true`, `max_combo=0`.

## Carry rules (`run_state.gd`)

- **Win**: `index++`; carried `health_pct = result.health_pct + restore%`
  (clamped 0–100); meter per rule (`none` → 0, `percent` → `meter × pct/100`,
  `full` → meter). Ladder cleared → `finished = true`, `is_victory()` true.
- **Loss**: `lives--`, retry the **same** opponent at 100% health / 0 meter;
  `lives == 0` → run over.

## Fight-config seam (mode layer → fight scene)

`RunState.fight_config()` returns the Dictionary the host passes to the fight
scene on `next_fight_requested`:

```json
{ "p1": { "id": "goku", "health_pct": 71.4, "meter": 33.0 },
  "p2": "frieza", "difficulty": 0.73, "stage": "dragonball",
  "mode": "arcade",
  "modifiers": { "boss": false, "index": 4,
                 "enemy_health_mult": 1.0, "enemy_damage_mult": 1.0,
                 "time_limit_seconds": 99, "seed": 4 } }
```

The fight scene reads `p1`/`p2` ids to spawn fighters, applies carried
`health_pct`/`meter` to P1 at spawn, feeds `difficulty` + `enemy_*_mult` into
the adaptive AI profile (`scripts/ai/profiles.gd` seam), selects `stage`, and
returns the result contract above on fight end. The boss flag lets W45/W9 add
boss behavior (extra health, phase AI) without mode-layer knowledge.

## Persistence schema (versioned JSON at `user://modes/run_state.json`)

```json
{ "schema_version": 1, "mode_id": "arcade", "player_id": "goku",
  "index": 7, "lives": 2, "score": 8420, "health_pct": 55.0,
  "meter": 20.0, "seed": 3, "finished": false, "results": [ ... ] }
```

`RunState.save(path = SAVE_PATH)` / `RunState.load_from(path)`; a schema
mismatch or corrupt file returns `null` (fresh run) — never a crash.

## Orchestrator wiring checklist (`main.gd`, W-root)

1. Mode select → `RunState.start(mode_id, player_id, seed)` (or
   `RunState.load_from()` to resume) → `run.save()` after every fight.
2. Instantiate `res://scenes/modes/boss_rush.tscn`; call `screen.setup(run)`.
3. `screen.next_fight_requested` → pass `config` into the fight scene (W45).
   Fight end → `run.record_result(result)` → `run.save()` → back to screen,
   or `screen.finish_run()` → `run_completed` → results screen (W10b) fed by
   `Scoring.results_summary`.
4. `screen.run_abandoned` → discard/keep save per menu design, return to mode
   select.
5. Signals carried: `next_fight_requested(config: Dictionary)`,
   `run_abandoned()`, `run_completed(summary: Dictionary)`.
