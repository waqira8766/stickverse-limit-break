# Save Migration — Godot build

Profile persistence and versioned migration for `scripts/progression/`
(`profile.gd` = `PlayerProfile`, `save_store.gd` = `SaveStore`). Ports the
browser build's IndexedDB profile (`src/progression/ProfileTypes.ts`,
`ProfileStore.ts`) to JSON at `user://profile.json`.

## Supported schema versions

| Version | Meaning |
| --- | --- |
| `0` / missing | Legacy pre-versioned save. Migrated to 1 (identity transform + normalization). |
| `1` | Current (`SCHEMA_VERSION = 1` in both `profile.gd` and `save_store.gd`; bump together). |
| `> 1` | Written by a newer build. **Rejected** (`migrate_dict`/`migrate_document` return `{ok: false, error, data}` with the input deep-duplicated and untouched). The store keeps the previous profile and plays on. |

## Normalizer guarantees (`PlayerProfile.from_dict` / `parse_json`)

Parsing and normalization never throw. Any invalid input yields the default
profile (500 currency, five starters, 25 records), never a crash. On success:

- `currency` clamped to `>= 0` (missing → starting 500).
- `mastery` is **recomputed from XP** (`Mastery.mastery_from_total_xp`), never
  trusted from the file; clamped to 1..100. A `mastery` field is only a hint
  for the XP floor. Fighter XP clamped to `0..29205`.
- Starting roster (`goku luffy naruto jotaro ichigo`) always restored in
  `unlockedFighters`, even if absent or cleared.
- Exactly the **25 canonical fighter ids** are kept; unknown ids are dropped
  from `unlockedFighters`, `unlockedForms` and `fighters` (records rebuilt).
- Missing `totals`, `achievements`, `unlockedForms`, per-fighter fields and
  upgrade ranks are filled with defaults; totals are maxed against the
  per-fighter sums to survive partial saves.

## Browser → Godot field mapping

The browser exports camelCase; the Godot in-memory shape is snake_case.
`parse_json` accepts **both** key styles (`schemaVersion` / `schema_version`),
plus the stored-record wrapper `{"key", "schemaVersion", "savedAt", "profile"}`.

| Browser (camelCase) | Godot (snake_case) | Notes |
| --- | --- | --- |
| `schemaVersion` | `schema_version` | version gate, see table above |
| `playerId` | `player_id` | |
| `createdAt` / `updatedAt` | `created_at` / `updated_at` | wall-clock ms |
| `currency` | `currency` | clamped ≥ 0 |
| `totalXp` | `total_xp` | maxed vs Σ fighter XP |
| `unlockedFighters` | `unlocked_fighters` | unknown ids dropped, starters re-added |
| `unlockedForms` | `unlocked_forms` | roster ids only |
| `achievements.{progress,unlocked,unlockedAt}` | `.{progress,unlocked,unlocked_at}` | `unlockedAt: null` → `-1` |
| `totals.*` | `totals.*` | camelCase → snake_case keys |
| `flags.debugUnlockAll` | `flags.debug_unlock_all` | bool-coerced |
| `fighters.<id>.fighterId` | record key `fighter_id` | only the 25 canonical ids |
| `.xp` | `xp` | clamped 0..29205 |
| `.mastery` | — | hint only; recomputed from XP |
| `.matches/.wins/.losses/.draws` | same names | |
| `.totalDamage` | `total_damage` | |
| `.ultimatesLanded` | `ultimates_landed` | |
| `.parries` | `parries` | |
| `.bestCombo` | `best_combo` | |
| `.formsUsed` | `forms_used` | string list |
| `.upgradeRanks` | `upgrade_ranks` | values clamped 0..5 |
| `.challenge.{progress,completed,completedAt}` | `.{progress,completed,completed_at}` | |
| `.lastPlayedAt` | `last_played_at` | `null` → `-1` |

## Corruption policy

**Never destroy a save on a failed parse.** `SaveStore.import_json` and
`_load_or_default` return the error envelope and keep the previous profile
(memory and disk). Newer schemas are equally non-destructive. Writes are
atomic: temp file + rename, with a direct-write fallback and an in-memory
mode when no writable path exists.

## Test procedure

```bash
godot --headless --path godot -s tests/save_migration_test.gd
```

Covers: v1 byte-identical canonical round-trip, v0/legacy normalization
(numeric mastery, missing totals/achievements), negative currency and mastery
overflow clamps, unknown-id dropping, starter restoration, newer-schema
rejection (data untouched, live profile preserved), corrupt JSON (load fails
safely, previous profile stays), the browser wrapper import path, and
idempotent double saves. If the progression classes are missing or fail to
load, the suite falls back to a clearly-marked in-file contract reference
(`reference_normalize`) and tags affected assertions `CONTRACT-ONLY` in the
result line.
