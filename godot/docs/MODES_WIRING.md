# Mode wiring (menu → ladder → fight → results → ladder)

Status: modes layer is complete and tested (`tests/modes_wire_test.gd` 43/43;
`tests/modes_test.gd` 48/48). Nothing in `scripts/ui/` or `scripts/fight/`
needs to change for wiring — the glue is `RunState.start_match_config()`.

## Loop

```
mode_select ──"Boss Rush"──> RunState.start("boss_rush", player_id, seed)
     │                              │
     │                    BossRushScreen.setup(run)
     │                    next_fight_requested(config) ──┐
     │                                                   ▼
     │                            FightScene.start_match(RunState.start_match_config(i))
     │                                                   │ match_finished(winner, reward)
     │                                                   ▼
     │                            run.record_result(to_fight_result(reward))
     │                                win  → next fight (carry health/meter)
     │                                loss → life−1, retry same opponent
     │                                run over → run_completed(summary)
     ▼                                                 │
results screen ◄── Scoring.results_summary(cfg, run) ◄─┘
     └── rematch/continue → back to BossRushScreen (reload via RunState.load_from())
```

## Glue: `run_state.fight_config()` → `FightScene.start_match()`

| fight_config() | start_match()/MatchController expects | resolution in `start_match_config()` |
| --- | --- | --- |
| `p1: {id, health_pct, meter}` (Dict) | `p1_id: String` | flatten → `p1_id`; **health_pct/meter DROPPED — no start_match key exists** (gap) |
| `p2: "id"` (String) | `p2_id: String` | rename |
| `difficulty: 0.5–1.5` (float) | `ai_difficulty: String` ("rookie/standard/ace/limit") | `difficulty_tier()`: <0.75 rookie, <1.05 standard, <1.35 ace, else limit |
| `modifiers` (single Dict) | `modifiers: [Dict, Dict]` per fighter | enemy_health_mult → P2 `defense_multiplier` (reciprocal); enemy_damage_mult → P2 `special_power_multiplier` |
| `modifiers.seed` (int) | `seed: String\|int` | pass int directly (ok) |
| `stage`, `mode` | **not consumed** | presentation-only; host swaps stage scene itself |

## Fight result → `record_result()` (the other gap)

`MatchController.match_finished(winner, reward)` emits `{winner, xp, currency, rounds, cpu, p1, p2}`.
`Scoring.fight_score()` needs `{won, health_pct, elapsed_ticks, used_ultimate, max_combo}`.
**`reward` lacks health_pct / elapsed_ticks / used_ultimate / max_combo** — the results screen
must build them from battle fighter state (health/max_health, sim tick count, meter-used flag,
max combo) before calling `run.record_result(...)`. Results screen should show:
`Scoring.results_summary()` → mode, score, fights won/fought, max_combo, lives_left, victory, rank.

## Persistence

Mid-run quit: `run.save()` → `RunState.load_from()` (schema-versioned JSON under
`user://modes/`). Integer fields survive round-trips (`_coerce_result` fixes Godot's
JSON int→float parsing). Menu should offer "Continue" when `RunState.load_from() != null`.
