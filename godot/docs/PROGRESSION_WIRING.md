# Progression wiring — boot sequence and per-frame pump

Status: wired (W-F10). `scripts/progression/*.gd` (W12) and
`scripts/ui_ext/progression_model.gd` (W49) are verified; only `main.gd`
integration remains, per CONTRACTS.md orchestrator ownership.

## Boot sequence (once, in `_ready` of main.gd — before any menu is shown)

```gdscript
const SaveStoreApi := preload("res://scripts/progression/save_store.gd")
const RewardsApi := preload("res://scripts/progression/rewards.gd")
const ProgressionModel := preload("res://scripts/ui_ext/progression_model.gd")

var store: SaveStoreApi = SaveStoreApi.open()  # user://profile.json
RewardsApi.register_fighter_specs(_load_specs("res://data/fighters/"))  # 25 JSON files
var progression := ProgressionModel.new()
progression.attach_store(store)
ui_service.set_progression_provider({
    "model": progression, "store": store,
})
ui_service.set_profile({
    "currency": store.get_profile().currency,
    "unlocked_fighters": store.get_profile().get_unlocked_fighter_ids(),
})
```

Notes:
- `SaveStore.open()` may fall back to memory mode in sandboxes; read
  `get_storage_mode()` and keep playing regardless.
- Spec registration fills `Rewards._spec_registry`, required by form gates,
  challenges and every `ProgressionModel` spec-shaped view. Register before
  menus build their galleries.
- `ui_service.set_profile()` copies a plain snapshot; refresh it after any
  spend (`progression.currency_view()` / `roster_mastery()` already read the
  live profile through `attach_store`).

## Per-frame `tick()` pump (mandatory)

`SaveStore` debounces writes by 300 ms. `commit()`/`update()` only arm the
timer; the actual disk write happens in `tick()`:

```gdscript
# main.gd _process — presentation side, NEVER inside sim ticks:
store.tick()  # returns true when a save flushed
```

Without this pump, mid-session mutations stay dirty and are only persisted by
`close()` (quit) or `save_now()`. First launch persists defaults immediately,
so the file always exists. `tick()` is presentation/persistence: it must run
outside the 60 Hz simulation, and its wall-clock reads never enter combat.

## Round end (results screen)

```gdscript
var reward := RewardsApi.grant_match_rewards(
    store.get_profile(), match_summary, store)  # store -> commit + debounce
ui_service.show_results(winner, progression.reward_summary_dictionary(reward))
```

Verified by `tests/progression_wire_test.gd` (94/94): gate, unlocks, rewards
(first-win once), form/upgrade economy, model views, tick pump, disk
round-trip.
