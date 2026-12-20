# `src/ai` — Adaptive CPU controller

Deterministic, frame-data-driven CPU opponents for **Stickverse: Limit Break**.
The AI reads live `Battle` state, emits the same `BTN` bitmask a human uses, and
never advances or mutates combat state itself.

| File | Responsibility |
| --- | --- |
| `AdaptiveAI.ts` | `AdaptiveAI` controller, `AISource` `InputSource` adapter, difficulty profiles, threat/defence/offence planning, input synthesis |
| `Tracking.ts` | `HabitTracker` player model: aggression, block/jump frequency, preferred range, whiff rate, guard/parry timing, reversals |
| `MoveKnowledge.ts` | Frame-data analysis of `normalSet`, `specials`, `moves.get(id)`; range/startup/recovery/guard-damage estimates from hit offsets and lunge travel |
| `Spatial.ts` | Yuka 0.7.8 steering intent (arrive + boundary flee + obstacle avoidance) for spacing/approach/retreat |
| `yuka.d.ts` | Narrow ambient typings for Yuka’s untyped ESM build |
| `AI.test.ts` | Lightweight deterministic checks (see “Tests” below) |

---

## Public API

### `AISource implements InputSource`

```ts
import { AISource } from './ai/AdaptiveAI';

const cpu = new AISource(battle, 1, 'ace', matchSeed);
const frame = inputManager.makeFrame(cpu); // calls cpu.sample() exactly once
battle.update(p1Frame, frame);
```

```ts
constructor(
  battle: Battle,
  side: 0 | 1,
  difficulty: AIDifficulty,   // 'rookie' | 'standard' | 'ace' | 'limit'
  seed?: number | string,     // defaults to `ai:${side}:${difficulty}`
);
```

- `kind: 'ai'`
- `label: 'CPU Ace'` (or the selected profile label)
- `sample(): RawInput` — advances the AI exactly one simulation tick and returns
  `{ held, latch, dirX, dirY }`.
- `connected(): true`
- `dispose(): void` — calls `ai.reset()`.

`InputManager.makeFrame()` converts `RawInput` into an immutable `InputFrame`
and derives `pressed` from held edges plus `latch`. The AI deliberately uses one
tick long presses (plus `latch`) so a tap is never lost between samples.

> **Cadence:** call `sample()` once per fixed 60 Hz simulation tick. Calling it
> multiple times for the same `battle.tick` returns the cached input and does not
> advance plans. Do not drive it from `requestAnimationFrame`.

### `AdaptiveAI`

```ts
import { AdaptiveAI } from './ai/AdaptiveAI';

const cpu = new AdaptiveAI(0, 'standard', seedOrRng);
const raw = cpu.tick(battle); // call once per simulation tick instead of AISource
cpu.reset();                  // new match: clears plan, observations and habits
const habits = cpu.habits;    // FighterHabits snapshot
```

```ts
constructor(
  side: 0 | 1,
  difficulty: AIDifficulty = 'standard',
  rngOrSeed: Rng | number | string = `ai:${side}:${difficulty}`,
  profileOverrides: Partial<AIProfile> = {},
);

tick(battle: Battle): RawInput;
reset(): void;
get habits(): FighterHabits;
```

Use **either** `AISource.sample()` **or** `AdaptiveAI.tick()` for a side, not
both: each call is one tick of the same internal clock. `tick()` does not mutate
`battle`, fighters, projectiles, zones, RNG or event buses. It only reads public
state.

`reset()` is for a new match. Round transitions are detected internally
(`battle.round` / intro → fight), and the runtime plan is cleared while learned
habits are preserved across rounds. A match restart (`battle.tick` going
backwards) also resets habits.

### `AIDifficulty` / `AIProfile`

| Difficulty | Reaction | Mistake | Parry | Anti-air | Aggression | Identity |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| `rookie` | 28 ticks (~0.47 s) | 20% | 8% | 38% | 0.42 | Hesitant, drops strings, guards late |
| `standard` | 19 ticks (~0.32 s) | 10% | 26% | 62% | 0.58 | Reads habits, punishes obvious whiffs |
| `ace` | 11 ticks (~0.18 s) | 4% | 52% | 84% | 0.72 | Delays attacks into parry habits, uses counters |
| `limit` | 7 ticks (~0.12 s) | 1.2% | 74% | 96% | 0.86 | Tight spacing, fast punishes, still not frame-perfect |

Additional profile fields: `blockChance`, `whiffPunishChance`, `comboChance`,
`specialChance`, `projectileChance`, `chargeChance`, `transformChance`,
`ultimateChance`, `defensiveBias`, `adaptation`, `wakeupDiscipline`.
`profileOverrides` can tune a test/boss instance without editing the table.

### `FighterHabits`

```ts
interface FighterHabits {
  ticks: number;
  aggression: number;          // 0..1 advance/attack time
  blockFrequency: number;      // 0..1 guard time
  jumpFrequency: number;       // jumps per 100 ticks
  preferredRange: number;      // world units at attack starts
  whiffRate: number;           // 0..1 whiffed attacks
  parryTiming: number;         // average guard lead in ticks (+ early)
  parryRate: number;           // 0..1 our attacks parried
  attackFrequency: number;     // attacks per 100 ticks
  crouchBlockRatio: number;    // 0..1 of block time in crouch guard
  stationaryRatio: number;     // 0..1 idle/crouch time
  projectileFrequency: number; // projectile specials per 100 ticks
  reversalFrequency: number;   // 0..1 wakeup attacks
  confidence: number;          // 0..1, 1 after ~4 s of observations
}
```

`HabitTracker.observe()` is fed once per fight tick from observable state
transitions only. Windows are exponential (roughly 1.5–3 s), so behaviour changes
visibly within a round:

- repeated jumps raise `jumpFrequency` → anti-air priority and anti-air spacing;
- frequent blocking raises `blockFrequency`/`crouchBlockRatio` → low/overhead
  mix-ups, guard damage and fewer blind light strings;
- whiffs raise `whiffRate` → the CPU baits just outside `preferredRange` and
  dash/teleport-punishes recovery;
- frequent attacks raise `aggression` → more block/parry and whiff punishment;
- early guard timing raises `parryTiming`/`parryRate` → the CPU hesitates or
  delays attack buttons so the player’s parry window expires;
- passive/stationary play → projectiles, zones and safe charge;
- wakeup attacks raise `reversalFrequency` → the CPU respects the wakeup and
  blocks instead of auto-meaty pressure.

---

## Behaviour

- **Spacing / approach / retreat**: Yuka `Vehicle` + `ArriveBehavior` targets the
  desired stand-off distance; `FleeBehavior` and `ObstacleAvoidanceBehavior`
  push away from arena walls. Targets are clamped to
  `[ARENA.minX + 0.7, ARENA.maxX - 0.7]`; the CPU refuses to retreat into a
  corner and jumps over or attacks out of one.
- **Discrete decisions stay discrete**: only movement intent comes from Yuka;
  normals, specials, blocking, dashing, jumping and ultimate/transform inputs are
  integer-tick button presses.
- **Reaction latency**: decisions use a delayed enemy snapshot
  (`reactionTicks ± jitter`). Self state is current, so the CPU knows its own
  recovery but cannot see a jump/whiff on frame one.
- **Intentional mistakes**: late/wrong-height guard, dropped combos, whiffed
  heavies at max range, over-eager jumps and unsafe charges. Mistake rate is per
  difficulty.
- **Defence**: threat prediction from enemy `moveId`/`moveTick` windows, move
  data and projectiles/zones. Chooses stand vs crouch guard from the incoming
  hit level, parries by entering block inside the 8-tick parry window, uses
  invulnerable/counter specials as reads, and backdashes when there is room.
- **Offence**: light chains confirmed by `comboHits`, heavy launchers, lows vs
  standing guard, overheads vs crouch guard, anti-airs, whiff/recovery punishes,
  guard-damage specials, rush/teleport/projectile/zone/dive specials with meter
  and cooldown checks.
- **Meter discipline**: preserves 100 meter for the cinematic ultimate; spends
  it only when the opponent is not invulnerable and the situation is sensible
  (low health, vulnerable state, time/match pressure). Transforms at ≥50 meter
  when safe and advantageous.
- **Charge**: only at long range when the opponent is passive/knocked down and
  no enemy projectile is ready; releases on threat.
- **Knockdown/wakeup**: buffers a fresh guard (or invuln/counter reversal) just
  before the 44-tick wakeup; respects a player with high `reversalFrequency`
  instead of blindly meaty-ing; times meaty pressure around the 8-tick wakeup
  invulnerability.
- **Air game**: jumps forward with drift and picks air heavy (overhead) vs
  crouch guard or air light for speed; air attacks only while airborne.
- **Fairness**: no reads of future state or private input state; no modifying
  buffers; the same `BTN` bits, input buffer and frame data as a human.

### Move data

`getMoveBook(definition)` caches `MoveFacts` per definition:

- startup / active / recovery / duration;
- effective reach = hit offset + hit radius + victim hurtbox radius + lunge
  travel at that hit window;
- per-window `hitLevel`, damage, launch, vertical reach;
- cost/cooldown/ability/air-ok/ground-ok/requiresDown/requiresForward;
- derived choices: `antiAir`, `overhead`, `low`, `fastestPunish`,
  `bestGuardBreak`, `safePoke`, `projectile`, `rush`, `dive`, `counter`,
  `teleport`, `zone`, `idealRange`.

Both Ryujin and Shiro are supported automatically; no character names are
hard-coded in decision logic.

---

## Determinism

- One seeded `Rng` per AI instance. No `Math.random`, `Date`, `performance.now`
  or render delta in this folder.
- The Yuka steering step always uses `FIXED_DT = 1/60`.
- Observation history is indexed by `battle.tick`; duplicate calls for the same
  tick return the cached raw input.
- Reaction jitter is drawn from the same seeded Rng at fixed 90–180 tick
  intervals.
- `AdaptiveAI.tick` is safe for replays: the same seed, battle seed and input
  history produce the same raw inputs.

### Yuka

Yuka 0.7.8 (MIT) is used only as a spatial planner. Its `Vehicle` is re-anchored
to the fighter’s real X each tick; `ArriveBehavior` pulls toward the spacing
target, `FleeBehavior` handles near-wall avoidance, and
`ObstacleAvoidanceBehavior` sees static boundary obstacles. No Yuka world,
entity manager or clock is created, so nothing runs outside the fixed tick. See
`yuka.d.ts` for the narrow typed surface.

---

## Tests

`AI.test.ts` covers:

1. same seed → identical input stream and fighter snapshots for 420 ticks;
2. `AdaptiveAI.tick` does not mutate fighter/battle state;
3. move books resolve anti-air/overhead/low/projectile data for both fighters;
4. `HabitTracker` learns block/jump/range habits;
5. all four difficulty profiles are present and ordered by reaction speed.

The repository-level `vitest.config.ts` currently includes only
`tests/unit/**/*.test.ts`; `src/ai/AI.test.ts` is typechecked by `tsc` and can be
included by the test owner when the AI milestone is wired into the verification
suite.

```bash
npx tsc --noEmit
```
