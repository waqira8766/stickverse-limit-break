# Progression UI View-Model — `ProgressionModel`

Owner: **W49** (`godot/scripts/ui_ext/progression_model.gd`).
Consumers: **W10** (`godot/scripts/ui/`). Data layer: **W12** (`godot/scripts/progression/` — do not edit from UI or this file).

`ProgressionModel` is a `RefCounted` view-model. The UI never touches
`SaveStore` / `PlayerProfile` / `Rewards` / `Upgrades` / `Mastery` directly; it
attaches a store/profile once and reads flattened Dictionaries.

## Wiring (exact calls W10 makes)

```gdscript
var model := ProgressionModel.new()
model.attach_store(store)          # SaveStore, profile object, or Dictionary
# or/and: model.attach_profile(profile)   # explicit override
```

- `attach_store(store)` accepts, in order: an object with `get_profile()`
  (SaveStore), a `{"profile": ...}` wrapper Dictionary, a profile object
  (has `get_fighter` or `currency`), an object with `to_dict()`, or a plain
  profile Dictionary. Shape mismatch → one `push_warning`, no crash.
- `attach_profile(profile)` overrides whatever the store exposes.
- `attach_modules({"rewards": SomeScript, ...})` — optional; lets tests swap
  duck-typed module scripts.

## Duck-typed contract with W12

Modules are resolved by `load()` at runtime from
`res://scripts/progression/{rewards,mastery,upgrades,profile}.gd` and verified
against a probe method (`get_form_states`, `get_mastery_progress`,
`can_purchase`, `create_default`) before use, so class renames or a missing
module degrade instead of crashing:

- **Views** (`roster_mastery`, `form_gallery`, `upgrade_tree`, `challenges`)
  return `[]` when their module is missing.
- **Currency** returns `{amount: 0, spendable: false}` without a profile.
- **Actions** return `{ok: false, reason: "progression module unavailable"}`.
- Every mismatch warns **once per key** (`push_warning`), never per frame.

Reads used from W12 (snake_case results): `get_fighter_progress`,
`get_fighter_spec` (spec registry — register specs with
`Rewards.register_fighter_specs()` at roster load or form/challenge data is
empty), `get_form_states`, `unlocked_form_count`, `get_achievement_states`,
`can_unlock_fighter` / `unlock_fighter`, `can_unlock_form` / `unlock_form`,
`get_upgrade_tree_for_fighter`, `get_upgrade_rank`, `upgrade_cost`,
`required_mastery_for`, `can_purchase` / `purchase_upgrade`,
`get_mastery_progress`, `get_mastery_rank`.

Writes: only via the three `try_*` actions, which delegate to the W12 functions
above and then call `store.commit()` (if the store has it). The model mutates
nothing else.

## View-model shapes

`roster_mastery() -> Array[Dictionary]` (canonical roster order):

| key | type | notes |
| --- | --- | --- |
| `id` | String | fighter id |
| `name` | String | spec name, prettified id fallback |
| `level` | int | mastery 1..100 |
| `xp` | int | lifetime XP |
| `xp_to_next` | int | 0 at mastery 100 |
| `rank_title` | String | "Initiate".."Limit Break", `"Mastery %d"` fallback |
| `bar_ratio` | float | 0..1, 1.0 when maxed |
| `unlocked_forms` | int | |
| `total_forms` | int | 0 when spec unregistered |

`currency_view() -> Dictionary`: `{amount: int, spendable: bool}`
(`spendable` = live profile and `amount > 0`).

`form_gallery(fighter_id) -> Array[Dictionary]`:

| key | type | notes |
| --- | --- | --- |
| `name`, `short_name` | String | |
| `unlocked` | bool | purchased |
| `ready` | bool | mastery gate met, not yet purchased |
| `cost` | int | currency cost |
| `unlock_mastery` | int | gate |
| `current_mastery` | int | fighter's level |
| `aura` | String | hex color from spec (`#ffffff` fallback) |
| `upgraded_special` | String | move id from spec |
| `purchasable` | bool | gate + ownership + affordability all pass |

`upgrade_tree(fighter_id) -> Array[Dictionary]` — exactly 6 nodes:

| key | type | notes |
| --- | --- | --- |
| `node_id` | String | `energyEfficiency`, `mobility`, `defense`, `cooldown`, `comboCapacity`, `specialPower` |
| `label` | String | e.g. "Ki Flow" |
| `description` | String | |
| `rank` | int | current 0..5 |
| `max_rank` | int | 5 |
| `effect_text` | String | "+3% per rank" / "Fully upgraded" |
| `mastery_required` | int | for the NEXT rank (base value when maxed) |
| `cost` | int | next-rank cost, 0 when maxed |
| `prereq_met` | bool | |
| `purchasable` | bool | everything passes, including currency |

`challenges(fighter_id) -> Array[Dictionary]` — spec challenge first, then the
12 achievements: `{name, description, progress, target, complete, reward_text}`
(`reward_text` like `"+150 currency, +500 XP"`).

`reward_summary_dictionary(match_reward) -> Dictionary` — flattens
`Rewards.grant_match_rewards()` (snake_case or camelCase input):

```
{xp_total, currency_total, mastery_before, mastery_after, levels_gained,
 first_win, challenges_completed,
 achievements: Array[{id, name}], forms_ready: Array[String],
 fighter_id, outcome}
```

## Actions (all return `{ok, reason, ...}`)

```gdscript
model.try_unlock_fighter(fighter_id)            # + cost, currency
model.try_unlock_form(fighter_id, form_index)   # + cost, required_mastery
model.try_purchase_upgrade(fighter_id, node_id) # + cost, rank, next_rank
```

`reason` values on failure: `"progression module unavailable"`, or W12's own
envelope reasons (`"currency"`, `"mastery"`, `"already-unlocked"`,
`"fighter-locked"`, `"max-rank"`, `"prerequisite"`, `"unknown-fighter"`,
`"unknown-node"`, `"invalid-form"`), or `"unlock-failed"` / `"purchase-failed"`
if the module allowed it but the write failed. On success the store is
committed; subsequent view reads reflect the new state.

## Formatting helpers (static)

```gdscript
ProgressionModel.format_number(12345)      # "12,345"
ProgressionModel.format_xp(29205)          # "29,205"
ProgressionModel.format_currency(500)      # "500" (optional suffix arg)
ProgressionModel.format_percent(0.425)     # "42%"
ProgressionModel.format_percent(0.425, 1)  # "42.5%"
```
