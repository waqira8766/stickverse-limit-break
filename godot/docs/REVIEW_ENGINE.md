# REVIEW_ENGINE — Supervisor 1 audit (engine / combat / fighters / animation / AI / abilities)

Audit date: 2026-12-21. Reviewer scope: `godot/scripts/{core,combat,fighters,animation,ai,abilities}` + `godot/tests/`.
`physics_k/` and `replay/` dirs do not exist; replay lives in `scripts/core/replay.gd` (audited).
**The tree is being written concurrently** — every number below was re-captured at the end of the
audit session; earlier-in-session numbers were worse (battle_test 31/32 + script errors,
ai_test parse errors, save_migration 24/36, fighter_sim `float(null)` crash). Workers are
actively fixing; treat this as a snapshot, not a verdict on anyone's final state.

## 1. Gate results (real numbers, captured this session)

| Gate | Result |
| --- | --- |
| `--headless --import` | rc=0, error_lines=0 — **weak gate**: it does not load scripts, so it does NOT catch the `move_loader.gd` parse error that breaks at runtime |
| `tests/run_tests.gd` | **5/5 passed**, rc=0 |
| `tests/roster_data_test.gd` | PASS — 25 fighters, 325 moves, 74 forms, 420 hit windows, 5 universes, 5 starters |
| `tests/battle_test.gd` | **99/99 passed**, rc=0 (current; earlier run was rc=1 with `SvcEvents` compile error) |
| `scripts/fighters/fighter_test.gd` | **63/63 passed** (chain resolution, transform, KO-in-transform, wakeup invuln, determinism hash) |
| `scripts/ai/ai_test.gd` | **67/67 passed**, 1 skipped |
| `scripts/abilities/abilities_test.gd` | **76/76 passed** |
| `scripts/animation/animation_test.gd` | **31/31 passed** |
| `tests/save_migration_test.gd` | **41/41 passed** (earlier 24/36) |
| `tests/vfx_test.gd` | **21/21 passed** (earlier run hung, rc=124) |
| `tests/combat_data_test.gd` | **rc=1 — FAIL**: 1 parse error (`move_loader.gd:336`), loader sections crash (`clear_cache`/`from_dictionary`/`list_fighter_ids` nonexistent) |
| `tests/ko_visibility_test.gd` | **rc=1 — FAIL**: blocked by `render/rig_builder.gd:271` parse error (render domain); sim-level KO checks pass, real-view/ragdoll checks cannot run |
| `tests/fight_test.gd` | **3/4 passed** — `controller present` FAIL: no fight scene controller wired |
| `scripts/core/core_test.gd` | **71/72 passed** — debug `attach()` fails headless (`data.tree` null during `-s _initialize`) |
| `scripts/core/replay_test.gd` | **21/23 passed** — `clean replay verifies ok` and `divergence at first checkpoint (60)` both FAIL |
| `bash tools_evidence/run_checks.sh` | exit 1 (combat_data, ko_visibility, fight_test flagged) |

Domain inventory: 34 scripts in my scope (155 project-wide), 25 fighter JSONs, 325 moves.

## 2. Invariant audit

**Determinism (PASS).** No `randi(`/`randf(`/`Time.`/`OS.get_ticks`/frame-`delta` in any sim path
(grep clean across core/combat/fighters/ai/abilities/animation). All randomness flows through
`Rng` (xorshift128, 32-bit masked, TS-exact) or `AnimHash` (pure FNV-1a). `FixedStep` converts
wall delta to an integer tick count, clamps (0.1 s) and caps at 4 substeps; `Battle.tick()` and
`FighterSim.simulate()` each advance exactly one tick. `FighterSim._approach(value, target, delta)`
is a fixed per-tick lerp constant, not frame time — correctly named-ish but worth renaming to
`per_tick` to avoid future confusion. Hitstop freezes fighter/projectile/timer inside the sim
only (`battle.gd:224-227`).

**BTN parity (PASS).** `SimConst.BTN` bits `1<<0..1<<16` match `src/input/InputFrame.ts` exactly
(verified line-by-line + `run_tests.gd` assertion). `AdaptiveAI._commit_raw` masks output to
ALLOWED_BITS and emits both `dirX` and `dir_x` aliases.

**Float determinism (one real defect).** `StateHash` sorts keys and quantizes floats at 1e-4 —
good. But `Replay.save()` writes int64 checkpoint hashes as JSON numbers; doubles lose bits
above 2^53 and every saved replay verifies false (reproduced: expected 8047055242487983104 vs
actual 8047055242487983724 at tick 30 with bit-identical states). See B2.

**State-key contract (PASS with drift risk).** `FighterSim.STATE_KEYS` is byte-for-byte the 26
CONTRACTS keys and `fighter_test.gd` asserts them. `Battle`'s dict fighters carry extra
documented keys (`guard`, `block_ticks`, `parry_cooldown`, `used_hits`, `move`…). The arbiter
duck-types these via `.get()` defaults — functional, but three systems now each define their
own view of "fighter state"; keep the contract list authoritative.

**Chain resolution (PASS).** `MoveDef.can_chain_into` honors `requires_forward`/`requires_down`;
`FighterSim` directional-chain behavior is tested 63/63 (forward/down/neutral fallback).

**KO/ragdoll visibility (UNPROVEN).** The contract test exists and its sim-level assertions pass
(`real sim: damage-to-zero enters ko state`), but every real-view assertion is gated behind the
`rig_builder.gd:271` parse error (render domain, not mine). No ragdoll/physics module exists.
The KO/ragdoll visibility contract cannot be certified until that file parses.

**Headless-safety (PASS, one fragile spot).** Sim modules never touch rendering/audio;
`ability_system.gd:1051-1057` discovers the `SvcEvents` autoload defensively. `battle.gd:124`
uses the bare `SvcEvents` identifier instead — it compiled in the latest run but failed earlier
while `project.godot` churned; adopt the defensive lookup.

## 3. Blocking defects (ranked)

| # | Severity | Where | What's wrong | Minimal fix |
| --- | --- | --- | --- | --- |
| B1 | Critical | `scripts/combat/move_loader.gd:336` | `static func _to_string(value, fallback)` shadows built-in `Object._to_string()` → MoveLoader does not compile → the 25-fighter data pipeline is dead in every headless run (loader statics nonexistent; combat_data_test rc=1) | Rename `_to_string`/`_to_string_name`/`_to_string_names`/`_to_int` helpers (e.g. `_as_str`, `_as_strname`) |
| B2 | Critical | `scripts/core/replay.gd` `save()`/`load()` | int64 state hashes > 2^53 serialized as JSON numbers are rounded to double precision → every saved replay diverges at the first checkpoint; replay determinism is unprovable | Serialize hashes as strings (or two 32-bit halves); parse with `String.to_int()` |
| B3 | Critical | `tests/fight_test.gd`, `scripts/main.gd` | No fight scene controller exists: Battle/FighterSim/AdaptiveAI are not wired into any gameplay scene; main.gd boots lighting + UI only. The game is not playable | Orchestrator: minimal fight scene wiring `FixedStep → Battle.tick → FighterSim via fighter_step seam` |
| B4 | High | `scripts/render/rig_builder.gd:271` (render domain — flagged, not mine) | Parse error blocks `ko_visibility_test` real-view assertions → KO/ragdoll contract unverifiable | Owner: type the `override` variable explicitly |
| B5 | High | `tools_evidence/run_checks.sh` step 1 | `--import` reports rc=0/error_lines=0 while move_loader fails to compile — the gate has a hole | Add a script-load sweep (`-s` a loader probe) or always run every `*_test.gd` |
| B6 | Medium | `scripts/combat/battle.gd` `_fallback_step` | Placeholder cannot start attacks/jumps/dashes (no LIGHT/HEAVY/UP handling) — harmless once the `fighter_step` seam is wired, but until then battle only moves via forced states | Wire the seam (B3); do not extend the fallback |

## 4. Nonblocking (for Astra)

1. Hurtbox + combo-scaling tables duplicated: `arbiter.gd:61-74` + `arbiter.gd Tuning.COMBO_SCALING` vs `geometry.gd:16-38` — same values today, drift tomorrow. Consolidate on `CombatGeometry`.
2. `used_hits` type mismatch: FighterSim uses `Dictionary`, Battle uses `Array`; `Arbiter._used_has` tolerates both. Pick one.
3. `battle.gd:124` bare `SvcEvents` identifier — use the `ability_system._bus()` defensive pattern.
4. `AdaptiveAI._combo_press` (adaptive_ai.gd:1570) skips chain candidates gated on `requires_down`/`requires_forward` instead of pressing the direction — the CPU never lands directional chain enders.
5. `core_test.gd` 71/72: `DebugApi.attach` fails in headless `-s` mode (root not ready during `_initialize`); either skip cleanly or attach via a deferred call.
6. Arbiter reads non-contract state keys (`guard`, `block_ticks`, `counter_used`, `move`…) with silent defaults — silent fallbacks can mask wiring bugs; consider logging once per key.
7. `SimConst.FIXED_DT` and `FIXED_DT_SECONDS` are duplicate constants.
8. Some suites print "N/N passed" even when sections abort on script errors (battle_test's "section ran to completion" sentinels are the fix — adopt in every suite).
9. `FighterSim._approach` parameter named `delta` (fixed per-tick constant) — rename to avoid a future determinism accident.
10. Parry result hardcodes `hitstop_ticks = 14` (`arbiter.gd:531`); confirm the TS value (Battle.ts used stopping 14? verify) — if tunable, move to `Tuning`.

## 5. Verdict

The deterministic core is genuinely close: Rng/SimInput/FixedStep/geometry/frame-data are faithful
TS ports with zero clock/random leakage, BTN parity is exact, FighterSim honors the state-key
contract and directional chains, and fighter/animation/AI/abilities suites (63/63, 31/31, 67/67,
76/76) pass with real assertions — battle_test at 99/99 shows the arbiter pipeline works end-to-end
in-process. But the engine is not trustworthy yet as a system: the move loader does not compile
(B1), so the 25-fighter data pipeline is dead in every headless run; the replay checkpoint format
corrupts its own hashes (B2), so the one mechanism that should *prove* determinism currently
proves the opposite; and nothing wires Battle+FighterSim+AI into a playable scene (B3). Fix B1/B2
(one rename + one serialization change), wire the fight scene, and make the rig parse — then the
deterministic core deserves trust.
