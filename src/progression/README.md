# Progression & Persistence

Local, offline, versioned player progression for Stickverse: Limit Break.

The module owns player currency, per-fighter XP/mastery, upgrade ranks, form
and fighter unlocks, challenges, achievements and lifetime totals. It has **no
network access**, no real-money purchases and no dependency on UI settings.

```
src/progression/
  ProfileTypes.ts   persisted schema + factories + match/result types
  Mastery.ts        XP curve, levels 1-100, form gates, stat baselines
  Upgrades.ts       data-driven 6-node upgrade tree + battle multipliers
  ProfileStore.ts   IndexedDB / localStorage / memory store with migrations
  Progression.ts    gameplay hooks, rewards, unlocks, challenges, achievements
```

## Quick start

```ts
import {
  ProfileStore,
  registerFighterSpecs,
  grantMatchRewards,
  isFighterUnlocked,
  getBattleStats,
} from './src/progression/Progression';

// Once at boot. Roster specs are optional but enable spec-driven challenges
// and form gates. Register only the specs the UI already loaded.
registerFighterSpecs(loadedRosterSpecs);

const store = await ProfileStore.open();
const profile = store.get();

const unsubscribe = store.subscribe((next) => {
  // refresh currency / roster / mastery widgets
});

// After a match (player is side 0):
const reward = grantMatchRewards(
  profile,
  {
    winner: battle.matchWinner,       // 0 = player, 1 = opponent, null = draw
    fighterId: playerSpec.id,
    ultimateLanded: matchStats.ultimateLanded,
    maxCombo: matchStats.maxCombo,
    parries: matchStats.parries,
    formsUsed: matchStats.formsUsed,   // e.g. ['SSJ', 'SSJ2']
    damageDealt: matchStats.damageDealt,
    durationTicks: battle.tick,
  },
  store,
);

console.log(reward.xpTotal, reward.currencyTotal, reward.achievementsUnlocked);

// Build stats for the next match:
const stats = getBattleStats(baseSpec.stats, profile, playerSpec.id);
store.close();
```

`registerFighterSpec(spec)` registers one spec; `registerFighterSpecs([...])`
registers many. Clearing is available as `clearFighterSpecRegistry()` for
tests. Passing a spec directly to `unlockedFormCount`, `getFormStates`,
`canUnlockForm` or `unlockForm` works without registration.

## `ProfileStore`

```ts
class ProfileStore {
  static open(): Promise<ProfileStore>;
  get(): PlayerProfile;
  update(mutator: (profile: PlayerProfile) => void): void;
  save(): Promise<void>;
  subscribe(listener: (profile: PlayerProfile) => void): () => void;
  reset(): Promise<void>;
  exportJson(): string;
  importJson(json: string): Promise<void>;
  close(): void;

  // Extras
  commit(): void;                        // notify + debounce after in-place edits
  readonly storageMode: 'indexeddb' | 'localstorage' | 'memory';
  readonly isClosed: boolean;
}
```

- `open()` never rejects because storage is unavailable. It tries IndexedDB,
  then localStorage, then memory. A corrupt IndexedDB record falls back to
  localStorage/memory instead of blocking boot.
- `get()` returns the live profile; use `update()` for normal mutations.
- `update(fn)` runs `fn` on the live profile, notifies subscribers immediately
  and schedules a debounced save (`PROFILE_SAVE_DEBOUNCE_MS = 300`).
- `save()` cancels the debounce and flushes immediately. Writes are serialized.
- `commit()` is for helpers such as `grantMatchRewards` that already mutated the
  live profile; it notifies and schedules persistence.
- `subscribe(fn)` does not fire immediately; it returns an unsubscribe function.
- `reset()` replaces the profile with a brand-new default and persists it.
- `exportJson()` is pretty-printed profile JSON. `importJson()` accepts exported
  profile JSON or a stored record wrapper; it migrates, validates and normalizes
  before replacing the profile. Invalid JSON throws; unknown fields are dropped.
- `close()` is synchronous and performs a best-effort final flush before closing
  the IndexedDB handle. Call `await store.save()` first if you need a guarantee.

Direct mutating helpers (`unlockFighter`, `unlockForm`, `purchaseUpgrade`,
`unlockAllForDebug`) do not know about the store. Run them inside
`store.update(() => { ... })` so subscribers and persistence fire, or call
`store.commit()` afterwards. `grantMatchRewards(profile, summary, store)` already
handles this when the store is passed.

### Storage schema

IndexedDB database:

```
Database:     stickverse
Version:      1
Object store: profiles        keyPath: 'key'
Index:        savedAt         keyPath: 'savedAt', unique: false
Record key:   'local-player'
```

Record shape:

```ts
interface StoredProfileRecord {
  key: 'local-player';
  schemaVersion: 1;           // mirrors the profile document version
  savedAt: number;            // Date.now()
  profile: PlayerProfile;
}
```

The database name/version/store names are exported constants:
`PROFILE_DB_NAME`, `PROFILE_DB_VERSION`, `PROFILE_OBJECT_STORE`,
`PROFILE_RECORD_KEY`, `PROFILE_LOCAL_STORAGE_KEY`.

Fallback localStorage key: `stickverse-profile-v1`, whose value is the profile
JSON itself (not the IndexedDB wrapper). If IndexedDB is missing, blocked,
private-mode-restricted or fails mid-write, the store downgrades automatically.

### Migrations

Two independent scaffolds:

- **Profile document** — `PROFILE_SCHEMA_VERSION` in `ProfileTypes.ts` and
  `PROFILE_MIGRATIONS` in `ProfileStore.ts`, keyed by destination version.
  Existing `schemaVersion: 0` or missing-version documents run the identity
  `1` migration and are normalized. Bump the constant and add `2: (raw) => ...`
  for the next shape change.
- **IndexedDB schema** — `PROFILE_DB_VERSION` and `DATABASE_MIGRATIONS` in
  `ProfileStore.ts`. Version 1 creates `profiles`; future versions add stores
  or indexes in the migration map.

Profiles from a newer build than the running code throw during import rather
than silently corrupting data. Every load/import is defensively normalized:
negative values clamp, mastery is recomputed from lifetime XP, the starting
roster is always restored, and missing fighters/fields get defaults.

## `PlayerProfile`

```ts
interface PlayerProfile {
  schemaVersion: number;
  playerId: string;                 // 'local-player' by default
  createdAt: number;
  updatedAt: number;
  currency: number;                 // soft currency only
  totalXp: number;                  // lifetime across all fighters
  unlockedFighters: FighterId[];    // starting five always present
  unlockedForms: Record<FighterId, string[]>; // stable form keys
  fighters: Record<FighterId, FighterProgress>; // all 25 initialized
  achievements: Record<string, AchievementProgress>;
  totals: ProfileTotals;
  flags: { debugUnlockAll: boolean };
}
```

Defaults: 500 currency, five starting fighters (`goku`, `luffy`, `naruto`,
`jotaro`, `ichigo`), mastery 1 and zero forms for everyone, all 25 fighter
records allocated. Use `createDefaultProfile(now?)`, `createFighterProgress(id)`
and `createProfileTotals()` for deterministic fixtures.

`MatchSummary`, `MatchReward`, `MatchRewardXp` and `MatchRewardCurrency` live in
`ProfileTypes.ts`. `MatchReward.currencyTotal` includes the first-win currency
bonus. `formsReady` is a list of stable form keys whose mastery gate is met but
which have not been purchased yet.

## Mastery (`Mastery.ts`)

- Levels **1..100**, starting at 1.
- `xpToNext(level) = 50 + 5 × (level − 1)`, 0 at 100.
- Total XP to 100: **29,205**. A typical win grants 250–450 XP, so the full
  climb is roughly 80–100 matches rather than a grind.
- `masteryFromTotalXp(xp)` derives the level; `totalXpForMastery(level)` is the
  inverse boundary; `applyXp(fighter, amount)` mutates the fighter and returns
  the exact applied XP, level gain and new bar values.
- Mastery ranks: Initiate (1), Adept (10), Elite (25), Master (50), Limit (75),
  Limit Break (100).
- Small capped baseline: +4% max health, +2% damage, +2% meter gain at 100.
  This is intentionally weaker than upgrades.
- Form gates compare the fighter's level with `spec.forms[i].unlockMastery`.
  `formKey(form, index)` uses the trimmed `shortName`, then `name`, then
  `form-${index}`. Renaming a form requires a profile migration.

```ts
xpToNext(level): number
totalXpForMastery(level): number
masteryFromTotalXp(xp): number
applyXp(fighter, amount): XpApplication
getMasteryProgress(fighter): MasteryProgress
formMasteryChecks(fighter, spec): FormMasteryCheck[]
normalizeFighterStats(stats): FighterStats
normalizeStats(stats): FighterStats  // alias
applyMasteryStats(base, mastery): FighterStats
```

## Upgrades (`Upgrades.ts`)

Every fighter gets the same six generic nodes, tuned by archetype. Maximum rank
is **5** per node. Prerequisites:

| Node | Stat | Effect / rank | Mastery | Prerequisite |
| --- | --- | --- | --- | --- |
| `energyEfficiency` | energy cost | −3% | 1 | — |
| `mobility` | move speed | +2% | 3 | — |
| `defense` | damage taken | −3% | 5 | energy rank 1 |
| `cooldown` | special cooldown | −4% | 8 | energy rank 2 |
| `comboCapacity` | max combo | +1 hit | 12 | mobility rank 2 |
| `specialPower` | special damage | +4% | 18 | cooldown rank 2 |

Archetype tuning changes costs, effect strength and mastery requirements
(rushdown mobility/combo, zoner energy/cooldown, grappler/tank defense, weapon/
stand special power, speed mobility, trickster cooldown). Requirements scale
with the next rank: `min(80, base + rank × 3)`.

Cost:

```
cost = round(baseCost × 1.4^rank × (1 + requiredMastery / 100))
```

All costs are soft currency earned by playing; there is no real-money path.

```ts
purchaseUpgrade(profile, fighterId, nodeId): boolean
canPurchase(profile, fighterId, nodeId): UpgradePurchaseCheck
getUpgradeEffects(profile, fighterId, archetype?): UpgradeEffects
getUpgradeStates(profile, fighterId): UpgradeState[]
getUpgradeTree(archetype): readonly UpgradeNode[]
applyUpgradeEffects(base: FighterStats, effects: UpgradeEffects): FighterStats
```

`UpgradeEffects` exposes `energyCostMultiplier`, `cooldownMultiplier`,
`damageTakenMultiplier`, `maxHealthMultiplier`, `mobilityMultiplier`,
`comboCapacityBonus`, `specialDamageMultiplier`, purchased `ranks` and
`totalRanks`.

`applyUpgradeEffects` is the simple stat-folding path: it folds defense into
`maxHealth` and mobility into walk/run/air speed. Special power, energy cost,
cooldown and combo capacity remain live multipliers because they are
move-specific. If combat applies `damageTakenMultiplier` per hit, do **not** also
use the health-folded result, or defense is counted twice. `getBattleStats`
uses the folded path for callers that just want a `FighterStats`.

## Progression hooks (`Progression.ts`)

```ts
grantMatchRewards(profile, summary, store?, now?): MatchReward
isFighterUnlocked(profile, fighterId): boolean
unlockFighter(profile, fighterId): boolean
canUnlockFighter(profile, fighterId): FighterUnlockCheck
getUnlockedFighters(profile): FighterId[]
fighterUnlockCost(fighterId): number
unlockedFormCount(profile, spec): number
isFormUnlocked(profile, spec, formIndex): boolean
canUnlockForm(profile, spec, formIndex): FormUnlockCheck
unlockForm(profile, spec, formIndex): boolean
getFormStates(profile, spec): FormState[]
readyFormKeys(profile, spec): string[]
registerFighterSpec(spec): void
registerFighterSpecs(specs): void
evaluateAchievements(profile, fighterId, now?): AchievementEvaluation
getAchievementStates(profile): AchievementState[]
unlockAllForDebug(profile, now?): void
getBattleStats(baseStats, profile, fighterId, archetype?): FighterStats
```

### Match rewards

| Source | XP | Currency |
| --- | --- | --- |
| Win / loss / draw | 120 / 55 / 70 | 100 / 30 / 45 |
| Performance | damage/10 (max 100) + parries×6 (max 30) + ultimate 15 | damage/15 (max 70) + parries×2 (max 20) |
| Combo | maxCombo×5 (max 60) | — |
| First win with that fighter | 150 | 100 |
| Fighter challenge | `spec.challenge.rewardXp` | `spec.challenge.rewardCurrency` |
| Achievement | definition's `rewardXp` | definition's `rewardCurrency` |

Rewards are deterministic for a given profile/summary; `now` only stamps
timestamps. A draw is a played match and still grants the reduced rewards.
Combo challenge progress uses the best value; other challenge targets
accumulate (and clamp at the threshold). Challenges and achievements award
once.

The success callback is `MatchReward`, including per-category XP/currency,
mastery before/after, first-win flag, challenge completion, readiness of forms
and achievement ids.

### Fighter unlocks

`FIGHTER_UNLOCK_COSTS` covers all 25 ids. Starting fighters cost 0 and are
always unlocked. Costs range from 450 to 1000; a new profile starts with 500, so
the first unlock is one match away. `unlockFighter` checks the live profile
currency, spends it atomically and returns false without mutating on failure.

### Form unlocks

Forms are **not** auto-granted on level-up. A form needs both:

1. `mastery >= spec.forms[i].unlockMastery`
2. enough currency for its slot cost

Slot costs: `200, 350, 500, 700, 900, 1200`, then +250 per extra slot. The
profile stores the stable `formKey` per fighter. `readyFormKeys` tells the UI
which forms just became purchasable; `MatchReward.formsReady` surfaces the same
list after a match.

### Achievements

`ACHIEVEMENTS` defines twelve one-time achievements across wins, matches,
combos, parries, ultimates, damage, mastery, roster size, form count and total
upgrade ranks. Metric extraction is profile-wide; progress and unlocked state
are persisted in `profile.achievements`. Newly completed achievements grant
their rewards immediately and are reported in
`MatchReward.achievementsUnlocked`. `getAchievementStates(profile)` returns the
full catalog with zeroed fallbacks for entries not yet evaluated.

### Debug

`unlockAllForDebug(profile)` unlocks all fighters, sets mastery 100 and maxes
all six upgrade ranks for all 25 fighters, grants a 1,000,000 soft-currency
buffer, and sets `flags.debugUnlockAll`. That flag also treats every form as
unlocked for unregistered specs. Do not expose it in shipping UI.

## No pay-to-win

All currency is earned through play. There is no real-money currency, loot box,
random reward, time gate, or purchasable stat advantage. Upgrades are capped,
form unlocks also require mastery, and mastery's passive baseline is small
(+4% health / +2% damage at level 100).

## SSR / test safety

No browser global is touched at module load. IndexedDB, `localStorage` and
`setTimeout` are only accessed inside methods, guarded by `typeof` checks and
try/catch. In Node/Vitest the store reports `storageMode === 'memory'` and all
progression functions remain usable and deterministic (pass `now` for fixed
timestamps).
