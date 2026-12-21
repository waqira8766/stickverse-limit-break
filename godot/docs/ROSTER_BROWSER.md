# RosterBrowser — character select data layer (W48)

`scripts/ui_ext/roster_browser.gd` → `class_name RosterBrowser extends RefCounted`.
Read-only data layer consumed by `scripts/ui/character_select.gd` (W10). It loads
`data/roster_manifest.json` + `data/fighters/<id>.json`, enriches entries, and
answers filter/search/unlock/dossier/portrait/grid questions. Progression state
is a duck-typed `Dictionary` (W12's PlayerProfile seam — no class dependency).
It never writes data and never runs simulation.

## Usage

```gdscript
var browser := RosterBrowser.new()
var roster := browser.load_roster()          # cached; call once per screen
browser.apply_profile(profile)               # marks entry.available (W12 profile)
```

## Entry shape (`load_roster()` → `Array[Dictionary]`)

```json
{
  "id": "goku", "universe": "dragonball", "name": "Goku",
  "display_name": "GOKU", "archetype": "balanced",
  "unlock_cost": 0, "form_count": 6, "move_count": 13,
  "portrait_path": "res://assets/portraits/goku_front.png",
  "portrait_available": false,
  "available": true
}
```

- `available` defaults to `unlock_cost == 0` (starters) until `apply_profile`.
- Missing fighter file → entry skipped, `push_warning` once per id.

## API

| Call | Returns |
| --- | --- |
| `load_roster() -> Array[Dictionary]` | All 25 enriched entries (cached). |
| `universes() -> Array` | `[{"id":"all","name":"All"}, {"id":"dragonball","name":"Dragon Ball"}, …]` (5 universes in roster order). |
| `filter(universe: String) -> Array` | Entries for one universe id; `"all"`/`""` returns everything. |
| `search(query: String) -> Array` | Case-insensitive substring match on `name`/`id`. |
| `apply_profile(profile: Dictionary) -> void` | Marks `available` from `profile.unlockedFighters` / `unlocked_fighters` (Array of ids **or** Dictionary keyed by id). |
| `can_unlock(entry, profile) -> Dictionary` | `{ok, reason, cost, currency}`; `reason`: `"unlocked"`, `"insufficient_currency"`, or `""` when ok. Currency keys tried: `currency`, `zeni`, `coins`, `gold`. |
| `dossier(entry) -> Dictionary` | Info-panel payload (shape below). |
| `portrait(entry) -> Texture2D` | Loaded PNG or `null`; pair with `fallback_color()` for card art. |
| `fallback_color(id) -> Color` (static) | Deterministic HSV color from `Rng.hash_text(id)` — stable placeholder card art. |
| `grid_layout(count, viewport: Vector2i) -> Dictionary` | `{columns, rows, card_size: Vector2i, spacing, page_size}`. Landscape (≥1280×720): 6 cols, 150×190 cards, spacing 12, page 18. Portrait (390×844): 3 cols, 110×140 cards, spacing 8, page 12. |

## Dossier shape

```json
{
  "id": "goku", "name": "Goku", "display_name": "GOKU",
  "universe": "dragonball", "archetype": "balanced",
  "stat_bars": { "health": 0.71, "damage": 0.78, "speed": 0.87, "weight": 0.77 },
  "normals":   [ { "id": "goku_n0", "name": "Jab", "startup": 5, "damage": 32 } ],
  "specials":  [ { "id": "goku_s0", "name": "Kamehameha", "kind": "special",
                   "cost": 25, "cooldown": 240 } ],
  "ultimate":  { "id": "goku_ult", "name": "Supreme Kamehameha",
                 "damage": 370, "duration": 540 },
  "forms":     [ { "name": "Super Saiyan", "short_name": "SSJ",
                   "unlock_mastery": 2, "aura": "#ffd84d",
                   "upgraded_special": "goku_s0" } ]
}
```

- `stat_bars` are normalized 0..1: `health = maxHealth/1400`,
  `damage = damageMultiplier/1.3`, `speed = runSpeed/9.0`, `weight = weight/1.3` (clamped).
- `normals` = the 8 normals (name + startup + damage), `specials` = the 4
  specials (kind + energy cost + cooldown ticks), `ultimate` = damage + duration ticks.
- `forms` mirror the fighter JSON (`name`, `shortName`, `unlockMastery`, `aura`,
  `upgradedSpecial`).

## Integration calls for W10 (`character_select.gd`)

```gdscript
@onready var _browser := RosterBrowser.new()

func _ready() -> void:
    var roster: Array[Dictionary] = _browser.load_roster()
    if ProfileService != null:               # W12 seam, optional at boot
        _browser.apply_profile(profile_dict)
    _universe_tabs = _browser.universes()    # tab buttons: id + display name
    _grid_metrics = _browser.grid_layout(roster.size(), get_viewport_rect().size)

func _on_tab_changed(universe_id: String) -> void:
    _visible_entries = _browser.filter(universe_id)

func _on_search_changed(text: String) -> void:
    _visible_entries = _browser.search(text)

func _render_card(entry: Dictionary) -> void:
    var tex := _browser.portrait(entry)
    var card_color := RosterBrowser.fallback_color(entry.id) if tex == null else Color.WHITE

func _on_card_focused(entry: Dictionary) -> void:
    var info := _browser.dossier(entry)      # stat bars + move list + forms

func _on_card_activated(entry: Dictionary, profile: Dictionary) -> void:
    var gate := _browser.can_unlock(entry, profile)
    if entry.available:
        start_fight(entry.id)
    elif gate.ok:
        spend_and_unlock(entry.id, gate.cost)
    else:
        show_toast(gate.reason)              # "insufficient_currency"
```

Notes: entries are the browser's cached Dictionaries — read them, do not
rewrite keys outside `available` (set via `apply_profile`). Re-layout on
viewport resize by calling `grid_layout` again.
