# Roster Data (godot/data/fighters)

## Schema summary

Each `godot/data/fighters/<id>.json` (25 files, 5 universes × 5 fighters) exports:

- **Identity**: `id`, `universe`, `name`, `archetype`.
- **stats**: `maxHealth, walkSpeed, runSpeed, airSpeed, jumpVelocity, jumpSpeed, weight, damageMultiplier, meterGainMultiplier, energyRegen`.
- **style**: `bulk, hairType, outfit, weapon` + `palette { primary, secondary, accent, skin, hair, energy }` (all `#rrggbb`).
- **normalSet**: `lightChain[3]`, `heavy`, `forwardHeavy`, `downHeavy`, `airLight`, `airHeavy` — all keys resolve to move ids in the same file.
- **specials**: `s0..s3`; **ultimate**: `<id>_ult`.
- **moves**: 13 per fighter (8 normals, 4 specials, 1 ultimate) with frame data
  (`startup/active/recovery/duration`), `damage, reach, hitLevel, hitstun, blockstun,
  guardDamage, chains[], hits[]` (per-window: start/end/offset/radius/damage),
  `ability` (kind, element, damage, speed, radius, color...) on specials/ultimates.

## Validation rules (tests/roster_data_test.gd)

1. Exactly 25 fighter files; ids unique; `roster_manifest.json` starters (5) all exist.
2. Per fighter: 8 normals (`n0..n7`), 4 specials (`s0..s3`), 1 ultimate.
3. Frame sanity: `startup ∈ [3, 392]` (min 3 enforced; 392 = longest ult cinematic),
   `active ≥ 1`, `recovery ≥ 1`, `damage > 0`, `reach > 0`, `hitRadius > 0`.
4. Every `chain target` / `normalSet` reference resolves to a real move in-file.
5. Forms: 0–6 per fighter; `unlockMastery ∈ [0,100]`; `multipliers.damage/defense/speed > 0`; `aura` starts with `#`; names unique.
6. Ultimates: `hitLevel == "unblockable"`, `duration ∈ [480, 660]`, `damage > 300`.

## Real totals (verified 2026-12, Godot 4.8 headless)

325 moves, 74 forms, 420 hit windows across 25 files. **ALL CHECKS PASSED** (exit 0).
Frame data observed: startup 3–392, active 1–22, recovery 7–233, damage 8–450.

## Known tolerated quirks (from W5 export)

- **Multi-hit flattening**: some multi-hit moves are exported as a single move with
  `totalHits > 1` and flattened `hits[]` windows rather than separate sub-moves.
  This is intended exporter behavior, not data loss.
- Ult `damage` is per-move (350–450); the validator floor is 300, not 500 —
  canonical ults legitimately sit below 500.
- `ability` is `null` for normals by design; only specials/ultimates carry one.

## Adding a fighter

1. Add a spec to `src/fighters/roster` (TS side).
2. Run `tools/export_roster_godot.mjs` — it emits `<id>.json` with the schema above.
3. Re-run this validator; do not hand-edit the JSON.
