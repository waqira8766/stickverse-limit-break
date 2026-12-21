# AI Benchmark (Godot) — methodology, thresholds, interpretation

Tooling: `tools_ai/ai_benchmark.gd` (SceneTree script) + `tools_ai/run_benchmark.sh` (headless runner).
Report: `data/ai_benchmark_report.json` (regenerated on every run).

## What it measures

Deterministic AI-vs-AI matches: `Battle` (W3) steps two `FighterSim` (W4) instances driven by two `AdaptiveAI` (W9) controllers, one input frame per fighter per 60 Hz tick. Nothing render-, wall-clock- or quality-dependent enters the loop, so a given seed reproduces a given match byte-for-byte.

- **Quick mode** (default): the 5 roster starters vs each other — 10 pairings × both difficulties (`standard`, `ace`) = 20 matches.
- **Full mode** (`--full`): every ordered roster pair (side asymmetry included) × both difficulties. `--limit=N` caps the match count for smoke runs; `--roster=a,b,c` and `--difficulties=…` narrow the sweep.

Each match is capped at **7200 ticks = 120 in-game seconds** (rounds are 99 s, best-of-3, so the cap can truncate long matches; truncated matches count as non-KO and are marked `capped`).

## Per-match metrics

| Metric | Source |
| --- | --- |
| Hits landed (per side + total) | `hit` bus events, keyed by attacker |
| KOs / rounds completed | `roundEnd` events, reason `ko`/`double-ko` |
| Match length | ticks run ÷ 60 |
| Attacks started | `fighterEvent` `attackStart` + `chain` |
| Whiffs | attacks started − hits landed (spec-literal; blocked/parried attacks count as defended, and blocks/parries are reported separately) |
| Blocks / parries | `block` / `parry` bus events |
| Specials used | `attackStart`/`chain` whose move kind is `special` |
| Ultimates used | `ultimateStart` events |
| Transforms used | `fighterEvent` `transformStart` |
| Illegal states | NaN positions, out-of-bounds x, negative health, both fighters idle-in-range > 300 ticks (match aborts and the row is marked `illegal`) |

## Scope notes (honest measurement boundaries)

- **Ultimate cinematics** are resolved by a benchmark timeline (150 ticks, then 220 damage through `Battle.finish_cinematic`) until the W16 cinematic director lands.
- **Projectile/zone abilities are not simulated**: the ability-system adapter is W16 scope, so specials engage through their authored melee hit windows only. This depresses zoning characters' damage, symmetrically on both sides.

## Gate (regression floor)

```
PASS  <=>  KO rate >= 50%  AND  mean hits >= 20 per 120 s match
```

The KO rate is the share of matches with at least one KO round; mean hits are total clean hits by both fighters per match. These thresholds mirror the browser build's tuned floor. The gate is evaluated over all matches across both difficulties; the runner exits 1 on FAIL, 0 on PASS.

**SKIPPED** (exit 0): when `Battle` / `FighterSim` / `AdaptiveAI` cannot be resolved — checked first via `ClassDB.class_exists` over several plausible names, then via the canonical script paths with duck-type method validation — a `SKIPPED` report is written so CI is never blocked by mid-flight worker work. A class that resolves but lacks its expected methods is treated as absent, never trusted into a false PASS.

## How to interpret

- **Hits per match** is the primary engagement signal: it directly reflects whether the AI closes distance, whiff-punishes and converts. Blocks/parries high with hits low = turtle stalemate; whiff rate high = spacing/attack-selection problems.
- **KO rate** guards the damage pipeline end-to-end: a KO requires hits to actually land, meter/ultimate flow to work and round-end logic to fire.
- **Illegal states** must always be 0. Any non-zero row is a simulation bug regardless of the gate.
- Compare per-difficulty rows: `ace` should beat `standard` at equal seeds' pairing distribution, not lose to it.

## Historical comparison (browser build)

| | Before tuning | After tuning |
| --- | --- | --- |
| Hits per AI-vs-AI match | 2–17 | 36–64 |
| KOs | 0 | regular KOs, matches finish |

The Godot benchmark exists to catch exactly that class of regression: if the Godot port of the AI/combat stack lands in the 2–17-hit regime (whiffing past each other, no KOs), the gate fails and the numbers make the failure mode visible via blocks/parries/whiff breakdown.

## Known upstream issues surfaced (first run, 2026-12-21)

The first real run landed at **5 hits / 0 KO / 55% whiff** (goku vs luffy, standard, 120 s cap) — the broken regime — plus ~3.3k script errors per match, all pointing at two roster-data bugs in worker-owned files (not benchmark bugs; they bias the AI toward passivity because every failed call returns its default):

1. **`AdaptiveAI._can_connect`** (`scripts/ai/adaptive_ai.gd:1409`): `float(lunge.get("vertical", 0.0))` — roster JSON ships `"vertical": null` inside `lunge`, and `.get(key, default)` returns Nil when the key *exists* with a null value, so `float(Nil)` throws "Nonexistent 'float' constructor" on every connect prediction. Fix belongs to W9 (`null`-tolerant read) or the roster exporter (drop null keys).
2. **`FighterSim.invulnerable` getter** (`scripts/fighters/fighter_sim.gd:~348`): same pattern with `"invuln": null` → `var window: Array = move.get("invuln", [])` throws on every getter call. Fix belongs to W4 / `normalize_fighter` (coerce null to `[]`).

Both are guard conditions, so each error aborts just that call and returns the default — matches still run, but the AI's connect math is effectively disabled, which is precisely the pre-tuning browser symptom (few hits, zero KOs). The gate is expected to FAIL until these are fixed; that is the benchmark doing its job.
